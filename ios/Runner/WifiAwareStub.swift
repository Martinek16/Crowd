import Flutter
import UIKit
import Network

// MARK: - WifiAwarePlugin
// Wi-Fi Aware (NAN) implementation for Crowd.
//
// Hardware support: iPhone 12+ (A14 Bionic chip supports Wi-Fi Aware / NAN).
// All iOS versions: DTLS NWParameters (see makeNanParameters; the iOS 26 wifiAware branch never compiled).
// iOS 14.1+ (iPhone 12+, pre-iOS 26): Uses DTLS NWParameters without interface
//   constraint — the OS automatically selects the NAN interface on capable hardware.
//
// Sprint 5: Also runs WiFi-mode NWBrowser/NWListener (TCP, no interface constraint)
//   for Android↔iOS interop via mDNS on regular WiFi networks.
//
// Required entitlement (iOS 26+ explicit NAN): com.apple.developer.wifi-aware
// Required Info.plist key (iOS 26+): WiFiAwareServices

public class WifiAwarePlugin: NSObject, FlutterPlugin, FlutterStreamHandler {

    private var methodChannel: FlutterMethodChannel?
    private var stateEventChannel: FlutterEventChannel?
    private var dataEventChannel: FlutterEventChannel?
    var stateEventSink: FlutterEventSink?
    var dataEventSink: FlutterEventSink?

    private let ioQueue = DispatchQueue(label: "crowd.nan.io", qos: .userInitiated)

    // NAN state
    private var isAdvertising = false
    private var isBrowsing = false
    private var discoveredPeers: [[String: Any?]] = []
    private var connectedPeer: [String: Any?]? = nil
    private var nanLocalIpv6: String? = nil
    private var nanPeerIpv6: String? = nil
    private var nanClientIpv6List: [String] = []
    private var nanReady = false
    private var lastError: String? = nil

    // NAN connections (DTLS — used on all supported iOS versions)
    private var nanListener: NWListener? = nil
    private var nanBrowser: NWBrowser? = nil
    private var nanConnections: [NWConnection] = []

    // Sprint 5: WiFi-mode browser/listener (TCP, no interface constraint)
    // for Android↔iOS interop via mDNS on regular WiFi
    private var wifiListener: NWListener? = nil
    private var wifiBrowser: NWBrowser? = nil

    // NAN service configuration
    private let nanServiceType = "_crowd-sync._udp"
    private let nanPort: NWEndpoint.Port = 4445

    // Stored browse service name for auto-reconnect after connection loss
    private var lastBrowseServiceName: String = ""

    // issue-110: TXT payload set by `startMdnsHost` (carries the host's LAN IPv4);
    // a later `publish` keeps it instead of the NAN payload.
    private var mdnsHostInfo: String? = nil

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
        events(buildStateMap())
        return nil
    }

    public func onCancel(withArguments arguments: Any?) -> FlutterError? {
        stateEventSink = nil
        return nil
    }

    // MARK: - Method handling

    public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        let args = call.arguments as? [String: Any]
        switch call.method {
        case "isSupported":
            result(isNanSupported())

        case "getState":
            result(buildStateMap())

        case "start":
            guard isNanSupported() else { lastError = "notSupported"; emitState(); result(false); return }
            result(true)

        case "stop":
            stopAll()
            result(true)

        case "publish":
            let serviceName = args?["serviceName"] as? String ?? ""
            let serviceInfo = args?["serviceInfo"] as? String
            startNanListener(serviceName: serviceName, serviceInfo: serviceInfo)
            startWifiListener(serviceInfo: mdnsHostInfo ?? serviceInfo)
            isAdvertising = true; emitState()
            result(true)

        case "subscribe":
            let serviceName = args?["serviceName"] as? String ?? ""
            startNanBrowser(serviceName: serviceName)
            startWifiBrowser()
            isBrowsing = true; emitState()
            result(true)

        // issue-110: Bonjour bridge without the NAN path, so a free-Apple-ID
        // build (no multicast entitlement, no broadcast) still finds rooms and
        // is found on a shared LAN. `stop` ends both.
        case "startMdnsHost":
            mdnsHostInfo = args?["serviceInfo"] as? String
            startWifiListener(serviceInfo: mdnsHostInfo)
            result(true)

        case "startMdnsBrowse":
            startWifiBrowser()
            result(true)

        case "connect":
            result(true)

        case "disconnect":
            // NAN links only: Dart prunes a stale guest with this, and that must
            // not take down the Bonjour advertisement or browse (issue-110).
            disconnectNan()
            result(nil)

        case "startHostNan":
            result(true)

        case "sendNanData":
            let bytes = (args?["bytes"] as? FlutterStandardTypedData)?.data ?? Data()
            let targetIp = args?["targetIp"] as? String ?? ""
            let port = args?["port"] as? Int ?? 4445
            if !bytes.isEmpty { sendData(bytes, toIp: targetIp, port: port) }
            result(nil)

        case "sendNanMessage":
            let peerId = args?["peerId"] as? String ?? ""
            let bytes = (args?["bytes"] as? FlutterStandardTypedData)?.data ?? Data()
            if !bytes.isEmpty { sendNanMessage(bytes, toPeer: peerId) }
            result(nil)

        case "sendNanMessageToAll":
            // Sprint 1: send to all active NAN connections
            let bytes = (args?["bytes"] as? FlutterStandardTypedData)?.data ?? Data()
            if !bytes.isEmpty {
                let snapshot = nanConnections
                snapshot.forEach { $0.send(content: bytes, completion: .idempotent) }
            }
            result(nil)

        case "getNanClientAddresses":
            result(nanClientIpv6List)

        default:
            result(FlutterMethodNotImplemented)
        }
    }

    // MARK: - Support check

    private func isNanSupported() -> Bool {
        // Wi-Fi Aware hardware is present on iPhone 12+ (A14 Bionic and later).
        // iOS 14.1–25: uses DTLS NWParameters without interface constraint;
        //   the OS selects the NAN interface automatically on capable hardware.
        if #available(iOS 14.1, *) {
            return true
        }
        return false
    }

    // MARK: - NAN Listener (host/advertiser)
    // Works on all supported iOS versions (14.1+).
    // iOS 14.1–25: DTLS without constraint; OS picks NAN on capable hardware.

    private func startNanListener(serviceName: String, serviceInfo: String?) {
        nanListener?.cancel()
        nanListener = nil

        let params = makeNanParameters()

        do {
            let listener = try NWListener(using: params, on: nanPort)
            listener.service = Self.makeService(type: nanServiceType, info: serviceInfo)
            listener.newConnectionHandler = { [weak self] conn in
                self?.handleIncomingConnection(conn)
            }
            listener.stateUpdateHandler = { [weak self] state in
                guard let self else { return }
                switch state {
                case .ready:
                    self.nanReady = true
                    self.emitState()
                case .failed(let err):
                    self.lastError = "dataPathFailed"
                    self.nanReady = !self.nanConnections.isEmpty
                    NSLog("[Crowd/NAN] Listener failed: \(err)")
                    self.emitState()
                default: break
                }
            }
            // Room info rides in the service's TXT record (set above) for NAN browsers.
            listener.start(queue: ioQueue)
            nanListener = listener
            NSLog("[Crowd/NAN] Listener started (iOS \(ProcessInfo.processInfo.operatingSystemVersionString))")
        } catch {
            lastError = "dataPathFailed"
            NSLog("[Crowd/NAN] NWListener create failed: \(error)")
            emitState()
        }
    }

    // MARK: - NAN Browser (client/subscriber)
    // Works on all supported iOS versions (14.1+).

    private func startNanBrowser(serviceName: String) {
        lastBrowseServiceName = serviceName
        nanBrowser?.cancel()
        nanBrowser = nil

        let params = makeNanParameters()  // DTLS on every iOS version
        let desc = NWBrowser.Descriptor.bonjour(type: nanServiceType, domain: "local.")
        let browser = NWBrowser(for: desc, using: params)

        browser.browseResultsChangedHandler = { [weak self] results, _ in
            guard let self else { return }
            self.discoveredPeers = results.map { result in
                let peerId = String(format: "%x", result.endpoint.debugDescription.hashValue)
                return [
                    "id": peerId,
                    "serviceInfo": Self.txtInfo(result.metadata) as Any,
                    "discoveredAt": Int(Date().timeIntervalSince1970 * 1000),
                ]
            }
            self.emitState()
            if let first = results.first, self.nanConnections.isEmpty {
                self.connectToEndpoint(first.endpoint, params: params)
            }
        }
        browser.stateUpdateHandler = { [weak self] state in
            if case .failed(let err) = state {
                self?.lastError = "discoveryTimeout"
                NSLog("[Crowd/NAN] Browser failed: \(err)")
                self?.emitState()
            }
        }
        browser.start(queue: ioQueue)
        nanBrowser = browser
        NSLog("[Crowd/NAN] Browser started")
    }

    // MARK: - Sprint 5: WiFi-mode NWListener (mDNS for Android↔iOS on WiFi)
    // TCP, no interface constraint — registers mDNS so Android NsdManager finds us.

    private func startWifiListener(serviceInfo: String?) {
        // A running listener only gets its advertisement updated: cancel() is
        // asynchronous, and binding TCP 4447 again right away can fail with
        // "address in use", leaving no Bonjour at all (issue-110).
        if let running = wifiListener {
            running.service = Self.makeService(type: nanServiceType, info: serviceInfo)
            return
        }

        do {
            let listener = try NWListener(using: .tcp, on: 4447)
            // Room info in the TXT record so Android NsdManager reads it on resolve.
            listener.service = Self.makeService(type: nanServiceType, info: serviceInfo)
            // Registration only — reject all TCP connections (data goes via UDP 4444)
            listener.newConnectionHandler = { conn in conn.cancel() }
            listener.stateUpdateHandler = { [weak self, weak listener] state in
                switch state {
                case .ready:
                    NSLog("[Crowd/WiFi] mDNS service registered on WiFi")
                case .failed(let err):
                    NSLog("[Crowd/WiFi] mDNS listener failed: \(err)")
                    // Forget it so the next startMdnsHost / publish builds a new one.
                    DispatchQueue.main.async {
                        guard let self, let listener, self.wifiListener === listener else { return }
                        listener.cancel()
                        self.wifiListener = nil
                    }
                default:
                    break
                }
            }
            listener.start(queue: ioQueue)
            wifiListener = listener
        } catch {
            NSLog("[Crowd/WiFi] WiFi NWListener failed: \(error)")
        }
    }

    // MARK: - Sprint 5: WiFi-mode NWBrowser (discovers Android hosts via mDNS)
    // TCP, no interface constraint — finds Android NsdManager "_crowd-sync._udp" services.

    private func startWifiBrowser() {
        wifiBrowser?.cancel()
        wifiBrowser = nil

        let desc = NWBrowser.Descriptor.bonjour(type: nanServiceType, domain: "local.")
        let browser = NWBrowser(for: desc, using: .tcp)

        browser.browseResultsChangedHandler = { [weak self] results, _ in
            guard let self else { return }
            for result in results {
                let serviceInfo = Self.txtInfo(result.metadata)
                // Emit mdnsRoom to Flutter — join goes via UDP broadcast (no IP needed)
                DispatchQueue.main.async { [weak self] in
                    self?.dataEventSink?([
                        "type": "mdnsRoom",
                        "hostIp": "",
                        "port": 4444,
                        "serviceInfo": serviceInfo as Any,
                    ])
                }
            }
        }
        browser.stateUpdateHandler = { state in
            if case .failed(let err) = state {
                NSLog("[Crowd/WiFi] WiFi mDNS browser failed: \(err)")
            }
        }
        browser.start(queue: ioQueue)
        wifiBrowser = browser
        NSLog("[Crowd/WiFi] WiFi mDNS browser started (Android↔iOS interop)")
    }

    // MARK: - Connection management

    private func connectToEndpoint(_ endpoint: NWEndpoint, params: NWParameters) {
        let conn = NWConnection(to: endpoint, using: params)
        setupConnection(conn, isIncoming: false)
        conn.start(queue: ioQueue)
    }

    private func handleIncomingConnection(_ conn: NWConnection) {
        setupConnection(conn, isIncoming: true)
        conn.start(queue: ioQueue)
    }

    private func setupConnection(_ conn: NWConnection, isIncoming: Bool) {
        conn.stateUpdateHandler = { [weak self, weak conn] state in
            guard let self, let conn else { return }
            switch state {
            case .ready:
                self.nanReady = true
                let remoteDesc = conn.endpoint.debugDescription
                if isIncoming {
                    if !self.nanClientIpv6List.contains(remoteDesc) {
                        self.nanClientIpv6List.append(remoteDesc)
                    }
                } else {
                    self.nanPeerIpv6 = remoteDesc
                    self.connectedPeer = [
                        "id": remoteDesc,
                        "serviceInfo": nil as Any?,
                        "discoveredAt": 0,
                    ]
                }
                if !self.nanConnections.contains(where: { $0 === conn }) {
                    self.nanConnections.append(conn)
                }
                self.emitState()
                self.receiveLoop(on: conn)

            case .failed(let err):
                self.nanConnections.removeAll { $0 === conn }
                self.nanClientIpv6List.removeAll { $0 == conn.endpoint.debugDescription }
                self.nanReady = !self.nanConnections.isEmpty
                NSLog("[Crowd/NAN] Connection failed: \(err)")
                self.emitState()
                // Client-side: restart browser after 2s so peer rediscovery triggers reconnect
                if !isIncoming && self.isBrowsing && self.nanConnections.isEmpty {
                    let svcName = self.lastBrowseServiceName
                    self.ioQueue.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                        guard let self, self.isBrowsing, self.nanConnections.isEmpty else { return }
                        self.startNanBrowser(serviceName: svcName)
                    }
                }

            case .cancelled:
                self.nanConnections.removeAll { $0 === conn }
                self.nanClientIpv6List.removeAll { $0 == conn.endpoint.debugDescription }
                self.nanReady = !self.nanConnections.isEmpty
                self.emitState()

            default: break
            }
        }
    }

    // MARK: - Data receive loop

    private func receiveLoop(on conn: NWConnection) {
        conn.receiveMessage { [weak self, weak conn] data, _, isComplete, error in
            guard let self, let conn else { return }
            if let data, !data.isEmpty {
                let rxMs = Int(Date().timeIntervalSince1970 * 1000)
                let remoteDesc = conn.endpoint.debugDescription
                DispatchQueue.main.async {
                    self.dataEventSink?([
                        "type": "nanUdp",
                        "bytes": FlutterStandardTypedData(bytes: data),
                        "address": remoteDesc,
                        "port": 4445,
                        "rxMs": rxMs,
                    ])
                }
            }
            if error == nil {
                self.receiveLoop(on: conn)
            }
        }
    }

    // MARK: - Data send

    private func sendData(_ data: Data, toIp ip: String, port: Int) {
        if let exact = nanConnections.first(where: { $0.endpoint.debugDescription == ip }) {
            exact.send(content: data, completion: .idempotent)
        } else {
            // Send to ALL connections (Sprint 1 multi-client fix).
            // Use a snapshot copy to avoid crashing if a connection drops during iteration.
            let snapshot = nanConnections
            snapshot.forEach { $0.send(content: data, completion: .idempotent) }
        }
    }

    private func sendNanMessage(_ data: Data, toPeer peerId: String) {
        // Peer IDs handed to Dart are HASHED endpoint descriptions (see browse
        // result emission), so the raw-description comparison alone never
        // matched and every message went to the first connection. Match both
        // forms; keep .first as a last resort for the single-client case.
        let target = nanConnections.first {
            $0.endpoint.debugDescription == peerId ||
            String(format: "%x", $0.endpoint.debugDescription.hashValue) == peerId
        } ?? nanConnections.first
        target?.send(content: data, completion: .idempotent)
    }

    // MARK: - NWParameters factory

    /// Bonjour service named after the room, with the room info in its TXT record
    /// (iOS 16+: `NWTXTRecord` has no Data form before; older versions advertise the name only).
    private static func makeService(type: String, info: String?) -> NWListener.Service {
        // The room JSON goes in the TXT record. A Bonjour instance name is at
        // most 63 bytes and the JSON is longer, so it is not used as the name
        // where a TXT record is available (issue-110); Bonjour renames on a
        // clash ("CrowdSync (2)").
        if #available(iOS 16.0, *), let info {
            return NWListener.Service(name: "CrowdSync", type: type, domain: nil,
                                      txtRecord: NWTXTRecord(["info": info]))
        }
        return NWListener.Service(name: info ?? "CrowdSync", type: type)
    }

    /// The "info" entry of a Bonjour TXT record, if any.
    private static func txtInfo(_ metadata: NWBrowser.Result.Metadata) -> String? {
        if case .bonjour(let txt) = metadata { return txt.dictionary["info"] }
        return nil
    }

    private func makeNanParameters() -> NWParameters {
        // An iOS 26 branch bound to `NWInterface.InterfaceType.wifiAware`, which does not
        // exist in the iOS 26 SDK (Xcode 26.3): it never compiled (issue-102). Apple's
        // Wi-Fi Aware API is the separate WiFiAware framework; until it is adopted every
        // iOS version takes the path below.
        // iOS 14.1+ (iPhone 12+): DTLS without interface constraint.
        // OS selects NAN interface automatically on A14+ hardware.
        // iOS-only NAN — Android NAN uses raw UDP which is incompatible with DTLS.
        return NWParameters.dtls
    }

    // MARK: - Teardown

    private func disconnectAll() {
        wifiListener?.cancel(); wifiListener = nil
        wifiBrowser?.cancel(); wifiBrowser = nil
        disconnectNan()
    }

    /// NAN connections, listener and browser only; the Bonjour bridge stays.
    private func disconnectNan() {
        let snapshot = nanConnections
        snapshot.forEach { $0.cancel() }
        nanConnections.removeAll()
        nanListener?.cancel(); nanListener = nil
        nanBrowser?.cancel(); nanBrowser = nil
        connectedPeer = nil; nanPeerIpv6 = nil
        nanClientIpv6List.removeAll()
        nanReady = false
        emitState()
    }

    private func stopAll() {
        mdnsHostInfo = nil
        disconnectAll()
        isAdvertising = false; isBrowsing = false
        discoveredPeers.removeAll(); lastError = nil
        emitState()
    }

    // MARK: - State

    private func buildStateMap() -> [String: Any?] {
        return [
            "isSupported":               isNanSupported(),
            "isAvailable":               isNanSupported(),
            "isAwarePairingSupported":   false,
            "isEnabled":                 isAdvertising || isBrowsing,
            "isPublishing":              isAdvertising,
            "isSubscribing":             isBrowsing,
            "peers":                     discoveredPeers,
            "connectedPeer":             connectedPeer as Any?,
            "lastError":                 lastError as Any?,
            "nanLocalIpv6":              nanLocalIpv6 as Any?,
            "nanPeerIpv6":               nanPeerIpv6 as Any?,
            "nanClientIpv6List":         nanClientIpv6List,
            "nanReady":                  nanReady,
        ]
    }

    private func emitState() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.stateEventSink?(self.buildStateMap())
        }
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
