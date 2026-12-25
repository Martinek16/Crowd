import Flutter
import UIKit
import Network

// MARK: - WifiAwarePlugin
// The iPhone's side of the `crowd/wifi_aware` channel: finding rooms over Bonjour.
//
// iOS has no Wi-Fi Aware path here. Apple's needs a paid account's entitlement
// and is not adopted, so `isSupported` is false and the app never asks for one.
// Until build 192 this file also ran a "NAN" of its own: a DTLS listener and
// browser on the same Bonjour type. It had neither an identity nor a key, so no
// connection could complete; its rooms carried a peer id nobody could answer and
// its second advert had no address.
//
// What works on any iPhone, a free Apple ID included: the host advertises
// `_crowd-sync._udp` with the room and its own IPv4 in the TXT record, the guest
// browses for it, and everything else goes by UDP unicast on port 4444 from Dart.

public class WifiAwarePlugin: NSObject, FlutterPlugin, FlutterStreamHandler {

    private var methodChannel: FlutterMethodChannel?
    private var stateEventChannel: FlutterEventChannel?
    private var dataEventChannel: FlutterEventChannel?
    var stateEventSink: FlutterEventSink?
    var dataEventSink: FlutterEventSink?

    private let ioQueue = DispatchQueue(label: "crowd.nan.io", qos: .userInitiated)

    // All touched on the main queue only.
    private var roomListener: NWListener? = nil
    private var roomInfo: String? = nil
    private var hosting = false
    private var retryDelay = 1.0
    private var retry: DispatchWorkItem? = nil
    private var roomBrowser: NWBrowser? = nil

    private static let serviceType = "_crowd-sync._udp"

    // MARK: - Plugin registration

    public static func register(with registrar: FlutterPluginRegistrar) {
        let instance = WifiAwarePlugin()
        instance.setup(messenger: registrar.messenger())
    }

    public func setup(messenger: FlutterBinaryMessenger) {
        methodChannel = FlutterMethodChannel(name: "crowd/wifi_aware", binaryMessenger: messenger)
        stateEventChannel = FlutterEventChannel(name: "crowd/wifi_aware_events", binaryMessenger: messenger)
        dataEventChannel = FlutterEventChannel(name: "crowd/nan_data", binaryMessenger: messenger)

        methodChannel?.setMethodCallHandler { [weak self] call, result in
            self?.handle(call, result: result)
        }
        stateEventChannel?.setStreamHandler(self)
        dataEventChannel?.setStreamHandler(NanDataStreamHandler(plugin: self))
    }

    // MARK: - FlutterStreamHandler (state)

    public func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
        stateEventSink = events
        events(Self.state)
        return nil
    }

    public func onCancel(withArguments arguments: Any?) -> FlutterError? {
        stateEventSink = nil
        return nil
    }

    /// Wi-Fi Aware as Dart sees it on an iPhone: not there, never changes.
    private static let state: [String: Any] = [
        "isSupported": false,
        "isAvailable": false,
    ]

    // MARK: - Method handling

    public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        let args = call.arguments as? [String: Any]
        switch call.method {
        case "startMdnsHost":
            advertise(serviceInfo: args?["serviceInfo"] as? String)
            result(true)

        case "startMdnsBrowse":
            browse()
            result(true)

        case "stop":
            hosting = false
            retry?.cancel(); retry = nil
            retryDelay = 1
            roomListener?.cancel(); roomListener = nil
            roomBrowser?.cancel(); roomBrowser = nil
            result(true)

        case "getState":
            result(Self.state)

        case "isSupported", "isAvailable", "start", "publish", "subscribe", "connect":
            result(false)

        case "disconnect", "sendNanData", "sendNanDataAll", "sendNanMessage", "sendNanMessageMany":
            result(nil)

        case "getNanClientAddresses":
            result([String]())

        default:
            result(FlutterMethodNotImplemented)
        }
    }

    // MARK: - Host: advertise the room

    private func advertise(serviceInfo: String?) {
        hosting = true
        roomInfo = serviceInfo
        // A running listener only gets its advertisement updated: cancel() is
        // asynchronous, and two adverts of one room would be out for a moment
        // (issue-110).
        if let running = roomListener {
            running.service = Self.makeService(info: serviceInfo)
            return
        }

        do {
            // Any free port: nobody connects to it, and a fixed one can still be
            // taken by the listener that was just stopped.
            let listener = try NWListener(using: .udp, on: .any)
            listener.service = Self.makeService(info: serviceInfo)
            // The listener exists for its advertisement; the show runs on UDP 4444.
            listener.newConnectionHandler = { conn in conn.cancel() }
            listener.stateUpdateHandler = { [weak self, weak listener] state in
                switch state {
                case .ready:
                    NSLog("[Crowd/Bonjour] room advertised")
                    DispatchQueue.main.async {
                        guard let self, let listener, self.roomListener === listener else { return }
                        self.retryDelay = 1
                    }
                case .failed(let err):
                    NSLog("[Crowd/Bonjour] listener failed: \(err)")
                    // iOS takes the listener of a suspended app away: a new one,
                    // or the room stays invisible until its name changes.
                    DispatchQueue.main.async {
                        guard let self, let listener, self.roomListener === listener else { return }
                        listener.cancel()
                        self.roomListener = nil
                        self.advertiseAgain()
                    }
                default:
                    break
                }
            }
            listener.start(queue: ioQueue)
            roomListener = listener
        } catch {
            NSLog("[Crowd/Bonjour] listener create failed: \(error)")
            advertiseAgain()
        }
    }

    /// 1 s after a failure, then less and less often, up to 30 s.
    private func advertiseAgain() {
        let delay = retryDelay
        retryDelay = min(delay * 2, 30)
        retry?.cancel()
        let again = DispatchWorkItem { [weak self] in
            guard let self, self.hosting, self.roomListener == nil else { return }
            self.advertise(serviceInfo: self.roomInfo)
        }
        retry = again
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: again)
    }

    // MARK: - Guest: find rooms

    private func browse() {
        roomBrowser?.cancel()

        // Plain `.bonjour` never delivers the TXT record (metadata is `.none`), and
        // without it a room has no id, name or address (Apple forum 656570, 793555).
        let desc = NWBrowser.Descriptor.bonjourWithTXTRecord(type: Self.serviceType, domain: "local.")
        let browser = NWBrowser(for: desc, using: .udp)
        browser.browseResultsChangedHandler = { [weak self, weak browser] results, changes in
            let live = results.map { Self.txtInfo($0.metadata) }
            let gone = changes.compactMap { change -> String? in
                if case .removed(let result) = change { return Self.txtInfo(result.metadata) }
                return nil
            }
            DispatchQueue.main.async {
                // A replaced browser has nothing more to say.
                guard let self, let browser, self.roomBrowser === browser else { return }
                for info in gone { self.emitRoom("mdnsGone", info) }
                for info in live { self.emitRoom("mdnsRoom", info) }
            }
        }
        browser.stateUpdateHandler = { state in
            if case .failed(let err) = state {
                NSLog("[Crowd/Bonjour] browser failed: \(err)")
            }
        }
        browser.start(queue: ioQueue)
        roomBrowser = browser
    }

    /// The browser reports a service, not an address: the host's IPv4 is in the
    /// room info (`ip`).
    private func emitRoom(_ type: String, _ serviceInfo: String?) {
        dataEventSink?([
            "type": type,
            "hostIp": "",
            "port": 4444,
            "serviceInfo": serviceInfo as Any,
        ])
    }

    // MARK: - Bonjour service and TXT record

    /// Bonjour service with the room info in its TXT record
    /// (iOS 16+: `NWTXTRecord` has no Data form before; older versions advertise the name only).
    private static func makeService(info: String?) -> NWListener.Service {
        // The room JSON goes in the TXT record. A Bonjour instance name is at
        // most 63 bytes and the JSON is longer, so it is not used as the name
        // where a TXT record is available (issue-110); Bonjour renames on a
        // clash ("CrowdSync (2)").
        if #available(iOS 16.0, *), let info {
            return NWListener.Service(name: "CrowdSync", type: serviceType, domain: nil,
                                      txtRecord: NWTXTRecord(["info": info]))
        }
        return NWListener.Service(name: info ?? "CrowdSync", type: serviceType)
    }

    /// The "info" entry of a Bonjour TXT record, if any.
    private static func txtInfo(_ metadata: NWBrowser.Result.Metadata) -> String? {
        if case .bonjour(let txt) = metadata { return txt.dictionary["info"] }
        return nil
    }
}

// MARK: - NanDataStreamHandler

private class NanDataStreamHandler: NSObject, FlutterStreamHandler {
    weak var plugin: WifiAwarePlugin?
    init(plugin: WifiAwarePlugin) { self.plugin = plugin }

    func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
        plugin?.dataEventSink = events
        return nil
    }
    func onCancel(withArguments arguments: Any?) -> FlutterError? {
        plugin?.dataEventSink = nil
        return nil
    }
}
