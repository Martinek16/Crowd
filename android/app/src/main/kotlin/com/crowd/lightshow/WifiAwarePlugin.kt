package com.crowd.lightshow

import android.Manifest
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.LinkProperties
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.net.wifi.aware.*
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import androidx.core.content.ContextCompat
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.Inet6Address
import java.net.InetAddress
import java.net.InetSocketAddress
import android.util.Log
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicInteger
import org.json.JSONObject

/**
 * Wi-Fi Aware (NAN) plugin for Crowd.
 *
 * Android 8+ (API 26): NAN service discovery (publish/subscribe) + NAN messages.
 * Android 10+ (API 29): NAN data path — native UDP socket on port 4445.
 * All Android versions: mDNS bridge via NsdManager for Android↔iOS interop on WiFi.
 *
 * Sprint 1: NAN message fallback for clients beyond hardware data-path limit (~4–8).
 * Sprint 5: NsdManager registers/discovers "_crowd-sync._udp" so iOS NWBrowser finds us.
 *
 * Channels:
 *   crowd/wifi_aware        — MethodChannel + EventChannel (state)
 *   crowd/nan_data          — EventChannel (NAN packets + mDNS room events)
 */
class WifiAwarePlugin : FlutterPlugin, MethodChannel.MethodCallHandler,
    EventChannel.StreamHandler {

    private lateinit var context: Context
    private lateinit var methodChannel: MethodChannel
    private lateinit var stateEventChannel: EventChannel
    private lateinit var dataEventChannel: EventChannel

    private var stateEventSink: EventChannel.EventSink? = null
    private var dataEventSink: EventChannel.EventSink? = null
    private val mainHandler = Handler(Looper.getMainLooper())

    // Wi-Fi Aware session
    private var wifiAwareSession: WifiAwareSession? = null
    private var publishSession: PublishDiscoverySession? = null
    private var subscribeSession: SubscribeDiscoverySession? = null

    private var isPublishing = false
    private var isSubscribing = false
    // Bumped per publish/subscribe call; callbacks of an older call are ignored.
    private var publishGen = 0
    private var subscribeGen = 0
    private val discoveredPeers = mutableMapOf<String, Map<String, Any?>>()
    private val peerHandles = mutableMapOf<String, PeerHandle>()
    private var connectedPeer: Map<String, Any?>? = null
    private var lastError: String? = null

    // Listens for ACTION_WIFI_AWARE_STATE_CHANGED so the Dart layer is notified
    // (via the state EventChannel) when Wi-Fi Aware becomes available again —
    // e.g. the user re-enables Wi-Fi mid-session. attach() fails hard while the
    // radio is off and never retries on its own, so Dart re-attaches on this.
    private var awareStateReceiver: BroadcastReceiver? = null

    // NAN data path (UDP over NAN interface, API 29+)
    private var nanSocket: DatagramSocket? = null

    // Sender thread + resolved-peer cache for sendNanUdp — see there for why
    // neither the syscall nor the address parse belongs on the platform thread.
    private var nanSendThread: HandlerThread? = null
    private var nanSendHandler: Handler? = null
    private val nanAddrCache = ConcurrentHashMap<String, InetAddress>()
    private var nanLocalIpv6: String? = null
    private var nanPeerIpv6: String? = null
    private val nanClientIpv6Map = ConcurrentHashMap<String, String>()
    private var hostNanCallback: ConnectivityManager.NetworkCallback? = null
    private var clientNanCallback: ConnectivityManager.NetworkCallback? = null

    // NAN message sequence counter
    private val nanMsgId = AtomicInteger(0)

    // Debounce: prevent duplicate NAN data path requests on rapid rediscovery
    private val pendingConnectPeerIds = ConcurrentHashMap.newKeySet<String>()

    // ─── Sprint 5: mDNS bridge (NsdManager) ──────────────────────────────────
    private var nsdManager: NsdManager? = null
    private var nsdRegistrationListener: NsdManager.RegistrationListener? = null
    private var nsdDiscoveryListener: NsdManager.DiscoveryListener? = null
    private val resolvedNsdPeers = ConcurrentHashMap<String, String>()  // serviceName → hostIp

    // Room-specific NAN passphrase. Derived from roomId so only devices that know
    // the session's roomId can establish a NAN data path. Prevents rogue devices
    // from consuming scarce NAN data path slots (~4-8 per Android device).
    // Derived: "crowd_" + first 12 chars of roomId + "_nan". Stable per session.
    private var nanPassphrase = "crowd_nan_fallback"

    companion object {
        private const val NAN_PORT = 4445

        // Sprint 5: mDNS service type matching iOS NWBrowser "_crowd-sync._udp"
        private const val NSD_SERVICE_TYPE = "_crowd-sync._udp"
        private const val NSD_PORT = 4447  // registration-only port (data always on 4444)
    }

    // ─── Plugin lifecycle ─────────────────────────────────────────────────────

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        methodChannel = MethodChannel(binding.binaryMessenger, "crowd/wifi_aware")
        stateEventChannel = EventChannel(binding.binaryMessenger, "crowd/wifi_aware_events")
        dataEventChannel = EventChannel(binding.binaryMessenger, "crowd/nan_data")
        methodChannel.setMethodCallHandler(this)
        stateEventChannel.setStreamHandler(this)
        dataEventChannel.setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                dataEventSink = events
            }
            override fun onCancel(arguments: Any?) {
                dataEventSink = null
            }
        })
        registerAwareStateReceiver()
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        unregisterAwareStateReceiver()
        cleanup()
        methodChannel.setMethodCallHandler(null)
        stateEventChannel.setStreamHandler(null)
        dataEventChannel.setStreamHandler(null)
    }

    // ─── Wi-Fi Aware availability broadcast ───────────────────────────────────

    private fun registerAwareStateReceiver() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        if (awareStateReceiver != null) return
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(ctx: Context?, intent: Intent?) {
                if (intent?.action == WifiAwareManager.ACTION_WIFI_AWARE_STATE_CHANGED) {
                    // Radio toggled. If it went off, drop the stale session so the
                    // next attach starts clean; either way push state to Dart.
                    if (!isWifiAwareAvailable() && wifiAwareSession != null) {
                        // cleanup() clears lastError, so set the marker AFTER it
                        // or Dart never sees why the session dropped.
                        cleanup()
                        lastError = "wifiOff"
                    }
                    emitState()
                }
            }
        }
        val filter = IntentFilter(WifiAwareManager.ACTION_WIFI_AWARE_STATE_CHANGED)
        // System (protected) broadcast — NOT_EXPORTED is correct and avoids the
        // Android 14 "missing exported flag" crash on targetSdk 34+.
        ContextCompat.registerReceiver(
            context, receiver, filter, ContextCompat.RECEIVER_NOT_EXPORTED
        )
        awareStateReceiver = receiver
    }

    private fun unregisterAwareStateReceiver() {
        awareStateReceiver?.let { try { context.unregisterReceiver(it) } catch (_: Exception) {} }
        awareStateReceiver = null
    }

    // ─── Method calls ─────────────────────────────────────────────────────────

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "isSupported" -> result.success(isWifiAwareSupported())
            "isAvailable" -> result.success(isWifiAwareAvailable())
            "getState"    -> result.success(buildStateMap())
            "start"       -> startSession(result)
            "stop"        -> { cleanup(); emitState(); result.success(true) }

            "publish" -> {
                val serviceName = call.argument<String>("serviceName") ?: ""
                val serviceInfo = call.argument<String>("serviceInfo")
                publish(serviceName, serviceInfo, result)
            }
            "subscribe" -> {
                val serviceName = call.argument<String>("serviceName") ?: ""
                subscribe(serviceName, result)
            }
            "connect" -> {
                val peerId = call.argument<String>("peerId") ?: ""
                connectToPeer(peerId, result)
            }
            "disconnect"   -> { disconnectNan(); result.success(null) }
            "startHostNan" -> { startHostNanDataPath(); result.success(true) }

            "sendNanData" -> {
                val bytes    = call.argument<ByteArray>("bytes") ?: ByteArray(0)
                val targetIp = call.argument<String>("targetIp") ?: ""
                val port     = call.argument<Int>("port") ?: NAN_PORT
                if (bytes.isNotEmpty() && targetIp.isNotEmpty()) sendNanUdp(bytes, targetIp, port)
                result.success(null)
            }
            "sendNanMessage" -> {
                val peerId = call.argument<String>("peerId") ?: ""
                val bytes  = call.argument<ByteArray>("bytes") ?: ByteArray(0)
                if (peerId.isNotEmpty() && bytes.isNotEmpty()) sendNanMessage(peerId, bytes)
                result.success(null)
            }
            "getNanClientAddresses" -> result.success(nanClientIpv6Map.values.toList())

            else -> result.notImplemented()
        }
    }

    // ─── State EventChannel ───────────────────────────────────────────────────

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        stateEventSink = events
        emitState()
    }

    override fun onCancel(arguments: Any?) {
        stateEventSink = null
    }

    // ─── Feature detection ────────────────────────────────────────────────────

    private fun isWifiAwareSupported(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        return context.packageManager.hasSystemFeature(PackageManager.FEATURE_WIFI_AWARE)
    }

    /// Runtime availability: hardware supports NAN AND the Wi-Fi radio is on.
    /// WifiAwareManager.isAvailable() returns false while Wi-Fi is switched off,
    /// even though NAN does not need an access point.
    private fun isWifiAwareAvailable(): Boolean {
        if (!isWifiAwareSupported()) return false
        val mgr = context.getSystemService(Context.WIFI_AWARE_SERVICE) as? WifiAwareManager
            ?: return false
        return mgr.isAvailable
    }

    private fun hasRequiredPermissions(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            ContextCompat.checkSelfPermission(context, Manifest.permission.NEARBY_WIFI_DEVICES) ==
                    PackageManager.PERMISSION_GRANTED
        } else {
            ContextCompat.checkSelfPermission(context, Manifest.permission.ACCESS_FINE_LOCATION) ==
                    PackageManager.PERMISSION_GRANTED
        }
    }

    // ─── Session ──────────────────────────────────────────────────────────────

    private fun startSession(result: MethodChannel.Result) {
        if (!isWifiAwareSupported()) { lastError = "notSupported"; emitState(); result.success(false); return }
        if (!hasRequiredPermissions()) { lastError = "permissionDenied"; emitState(); result.success(false); return }
        // Radio off → attach() would just hit onAttachFailed. Report a distinct,
        // actionable error so the UI can tell the user to turn Wi-Fi on.
        if (!isWifiAwareAvailable()) { lastError = "wifiOff"; emitState(); result.success(false); return }
        if (wifiAwareSession != null) { result.success(true); return }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) { result.success(false); return }

        val mgr = context.getSystemService(Context.WIFI_AWARE_SERVICE) as? WifiAwareManager
            ?: run { lastError = "notSupported"; emitState(); result.success(false); return }

        try {
            mgr.attach(object : AttachCallback() {
                override fun onAttached(session: WifiAwareSession) {
                    // Dart times out after 5 s and calls start again, so two
                    // attaches can be in flight. Keep the first, close the rest.
                    if (wifiAwareSession != null) {
                        session.close()
                        mainHandler.post { result.success(true) }
                        return
                    }
                    wifiAwareSession = session; lastError = null; emitState()
                    mainHandler.post { result.success(true) }
                }
                override fun onAttachFailed() {
                    lastError = "attachFailed"; emitState()
                    mainHandler.post { result.success(false) }
                }
            }, mainHandler)
        } catch (e: SecurityException) {
            lastError = "permissionDenied"; emitState(); result.success(false)
        }
    }

    // ─── Publish (host) ───────────────────────────────────────────────────────

    private fun publish(serviceName: String, serviceInfo: String?, result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) { result.success(false); return }
        val session = wifiAwareSession ?: run { lastError = "sessionFailed"; emitState(); result.success(false); return }

        val configBuilder = PublishConfig.Builder()
            .setServiceName(serviceName)
            .setPublishType(PublishConfig.PUBLISH_TYPE_UNSOLICITED)
        if (serviceInfo != null) {
            configBuilder.setServiceSpecificInfo(serviceInfo.toByteArray())
            // Derive room-specific NAN passphrase so only devices that know
            // the session roomId can establish a NAN data path.
            try {
                val json = JSONObject(serviceInfo)
                val roomId = json.optString("roomId", "")
                if (roomId.isNotEmpty()) nanPassphrase = "crowd_${roomId.take(12)}_nan"
            } catch (_: Exception) {}
        }

        // A second publish (re-publish on Wi-Fi recovery) must replace the first,
        // not run beside it: two live sessions advertise the room twice and leak
        // the old one. The generation makes every callback of a replaced
        // session, started or still pending, a no-op.
        publishSession?.close(); publishSession = null; isPublishing = false
        // A host has no use for a subscribe session, and keeping one broke
        // replies: sendNanMessage picked it, while the guests' PeerHandles
        // belong to this publish session (handles are per session; their ids
        // can even collide across sessions).
        subscribeSession?.close(); subscribeSession = null; isSubscribing = false
        val gen = ++publishGen
        try {
            session.publish(configBuilder.build(), object : DiscoverySessionCallback() {
                override fun onPublishStarted(ds: PublishDiscoverySession) {
                    if (gen != publishGen) { ds.close(); return }
                    publishSession = ds; isPublishing = true; lastError = null; emitState()
                    logDataPathCapacity("publish")
                    startHostNanDataPath()
                    // Sprint 5: also register via mDNS for Android↔iOS interop on WiFi
                    startNsdRegistration(serviceInfo)
                }
                override fun onServiceDiscovered(
                    peerHandle: PeerHandle, serviceSpecificInfo: ByteArray?, matchFilter: List<ByteArray>?
                ) {
                    registerPeer(peerHandle, serviceSpecificInfo)
                }
                override fun onMessageReceived(peerHandle: PeerHandle, message: ByteArray) {
                    forwardNanMessage(peerHandle, message)
                }
                override fun onMessageSendSucceeded(messageId: Int) {}
                override fun onMessageSendFailed(messageId: Int) {
                    Log.w("WifiAware", "NAN message $messageId send failed")
                }
                override fun onSessionConfigFailed() {
                    // e.g. serviceInfo longer than the chip's limit. Without this
                    // the host looked "published" while nobody could find it.
                    Log.w("WifiAware", "NAN publish config failed")
                    if (gen != publishGen) return
                    isPublishing = false; lastError = "sessionFailed"; emitState()
                }
                override fun onSessionTerminated() {
                    // A replaced session must not clear its successor.
                    if (gen != publishGen) return
                    publishSession = null; isPublishing = false; emitState()
                }
            }, mainHandler)
            result.success(true)
        } catch (e: SecurityException) {
            lastError = "permissionDenied"; emitState(); result.success(false)
        }
    }

    // ─── Subscribe (client) ───────────────────────────────────────────────────

    private fun subscribe(serviceName: String, result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) { result.success(false); return }
        val session = wifiAwareSession ?: run { lastError = "sessionFailed"; emitState(); result.success(false); return }

        val config = SubscribeConfig.Builder()
            .setServiceName(serviceName)
            .setSubscribeType(SubscribeConfig.SUBSCRIBE_TYPE_PASSIVE)
            .build()

        // Same replace-not-duplicate rule as publish().
        subscribeSession?.close(); subscribeSession = null; isSubscribing = false
        val gen = ++subscribeGen
        try {
            session.subscribe(config, object : DiscoverySessionCallback() {
                override fun onSubscribeStarted(ds: SubscribeDiscoverySession) {
                    if (gen != subscribeGen) { ds.close(); return }
                    subscribeSession = ds; isSubscribing = true; lastError = null; emitState()
                    // Sprint 5: also start mDNS discovery for Android↔iOS interop on WiFi
                    startNsdDiscovery()
                }
                override fun onServiceDiscovered(
                    peerHandle: PeerHandle, serviceSpecificInfo: ByteArray?, matchFilter: List<ByteArray>?
                ) {
                    registerPeer(peerHandle, serviceSpecificInfo)
                    connectToPeerInternal(peerHandle.hashCode().toString())
                }
                // API 34+: the host went out of range or stopped publishing.
                // Forget it so Dart stops re-stamping the room (the room TTL
                // then removes it from the list). Never called below API 34.
                override fun onServiceLost(peerHandle: PeerHandle, reason: Int) {
                    if (gen != subscribeGen) return
                    val peerId = peerHandle.hashCode().toString()
                    discoveredPeers.remove(peerId)
                    peerHandles.remove(peerId)
                    emitState()
                }
                override fun onMessageReceived(peerHandle: PeerHandle, message: ByteArray) {
                    forwardNanMessage(peerHandle, message)
                }
                override fun onMessageSendSucceeded(messageId: Int) {}
                override fun onMessageSendFailed(messageId: Int) {
                    Log.w("WifiAware", "NAN message $messageId send failed")
                }
                override fun onSessionConfigFailed() {
                    Log.w("WifiAware", "NAN subscribe config failed")
                    if (gen != subscribeGen) return
                    isSubscribing = false; lastError = "sessionFailed"; emitState()
                }
                override fun onSessionTerminated() {
                    if (gen != subscribeGen) return
                    subscribeSession = null; isSubscribing = false; emitState()
                }
            }, mainHandler)
            result.success(true)
        } catch (e: SecurityException) {
            lastError = "permissionDenied"; emitState(); result.success(false)
        }
    }

    private fun registerPeer(peerHandle: PeerHandle, serviceSpecificInfo: ByteArray?) {
        val peerId = peerHandle.hashCode().toString()
        peerHandles[peerId] = peerHandle
        // Client side: derive the same passphrase from the host's serviceInfo roomId.
        if (serviceSpecificInfo != null) {
            try {
                val json = JSONObject(String(serviceSpecificInfo))
                val roomId = json.optString("roomId", "")
                if (roomId.isNotEmpty()) nanPassphrase = "crowd_${roomId.take(12)}_nan"
            } catch (_: Exception) {}
        }
        discoveredPeers[peerId] = mapOf(
            "id" to peerId,
            "serviceInfo" to serviceSpecificInfo?.let { String(it) },
            "discoveredAt" to System.currentTimeMillis(),
        )
        emitState()
    }

    private fun forwardNanMessage(peerHandle: PeerHandle, message: ByteArray) {
        val peerId = peerHandle.hashCode().toString()
        // A PASSIVE subscriber is never "discovered" by the publisher, so the
        // host first learns a client's handle here. Without it every reply
        // (JOIN_ACK, reject, pong, message-fallback sync) is dropped.
        peerHandles[peerId] = peerHandle
        mainHandler.post {
            dataEventSink?.success(mapOf(
                "type" to "nanMessage",
                "bytes" to message,
                "peerId" to peerId,
                "address" to "",
                "port" to 0,
            ))
        }
    }

    // ─── NAN message send ─────────────────────────────────────────────────────

    private fun sendNanMessage(peerId: String, payload: ByteArray) {
        val peerHandle = peerHandles[peerId] ?: return
        val session = publishSession ?: subscribeSession ?: return
        try {
            session.sendMessage(peerHandle, nanMsgId.getAndIncrement(), payload)
        } catch (e: Exception) {
            Log.w("WifiAware", "sendNanMessage failed: ${e.message}")
        }
    }

    // ─── NAN data path (API 29+ for IPv6) ────────────────────────────────────

    private fun connectToPeer(peerId: String, result: MethodChannel.Result) {
        connectToPeerInternal(peerId)
        result.success(true)
    }

    private fun connectToPeerInternal(peerId: String) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val discoverySession = subscribeSession ?: return
        val peerHandle = peerHandles[peerId] ?: return

        if (!pendingConnectPeerIds.add(peerId)) return  // debounce

        val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        clientNanCallback?.let { try { cm.unregisterNetworkCallback(it) } catch (_: Exception) {} }

        val cb = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                pendingConnectPeerIds.remove(peerId)
                connectedPeer = discoveredPeers[peerId]; lastError = null; emitState()
            }
            override fun onCapabilitiesChanged(network: Network, nc: NetworkCapabilities) {
                extractPeerIpv6FromCaps(nc)
            }
            override fun onLinkPropertiesChanged(network: Network, props: LinkProperties) {
                extractLocalNanIpv6(props)
                if (nanSocket == null) startNanSocket(network)
            }
            override fun onUnavailable() {
                pendingConnectPeerIds.remove(peerId)
                lastError = "dataPathFailed"; emitState()
            }
            override fun onLost(network: Network) {
                pendingConnectPeerIds.remove(peerId)
                connectedPeer = null; nanPeerIpv6 = null; stopNanSocket(); emitState()
            }
        }
        // Runs inside an Aware callback, not a method handler, so an uncaught
        // SecurityException (no CHANGE_NETWORK_STATE), or an IAE/ISE from the
        // specifier builder, would kill the process.
        try {
            val req = NetworkRequest.Builder()
                .addTransportType(NetworkCapabilities.TRANSPORT_WIFI_AWARE)
                .setNetworkSpecifier(buildNetworkSpecifier(discoverySession, peerHandle))
                .build()
            clientNanCallback = cb
            cm.requestNetwork(req, cb, mainHandler)
        } catch (e: Exception) {
            Log.w("WifiAware", "client requestNetwork failed: ${e.message}")
            clientNanCallback = null
            pendingConnectPeerIds.remove(peerId)
            lastError = "dataPathFailed"; emitState()
        }
    }

    private fun startHostNanDataPath() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return  // host-side NAN data path requires API 29+
        val session = publishSession ?: return
        val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager

        hostNanCallback?.let { try { cm.unregisterNetworkCallback(it) } catch (_: Exception) {} }

        val cb = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) { lastError = null; emitState() }
            override fun onCapabilitiesChanged(network: Network, nc: NetworkCapabilities) {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    @Suppress("DEPRECATION")
                    val nanInfo = nc.transportInfo as? WifiAwareNetworkInfo
                    val peerIp = nanInfo?.peerIpv6Addr?.hostAddress
                    if (peerIp != null) {
                        nanClientIpv6Map[network.toString()] = peerIp
                        emitState()
                    }
                }
            }
            override fun onLinkPropertiesChanged(network: Network, props: LinkProperties) {
                extractLocalNanIpv6(props)
                if (nanSocket == null) startNanSocket(network)
            }
            override fun onLost(network: Network) {
                nanClientIpv6Map.remove(network.toString()); emitState()
            }
        }
        // Called from onPublishStarted — see connectToPeerInternal for why this
        // must not throw.
        try {
            val req = NetworkRequest.Builder()
                .addTransportType(NetworkCapabilities.TRANSPORT_WIFI_AWARE)
                .setNetworkSpecifier(buildNetworkSpecifier(session, null))
                .build()
            hostNanCallback = cb
            cm.requestNetwork(req, cb, mainHandler)
        } catch (e: Exception) {
            Log.w("WifiAware", "host requestNetwork failed: ${e.message}")
            hostNanCallback = null
            lastError = "dataPathFailed"; emitState()
        }
    }

    private fun buildNetworkSpecifier(
        session: DiscoverySession,
        peerHandle: PeerHandle?
    ): android.net.NetworkSpecifier {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val builder = if (peerHandle != null) {
                WifiAwareNetworkSpecifier.Builder(session, peerHandle)
            } else {
                // Host side — session is always PublishDiscoverySession when peerHandle is null
                WifiAwareNetworkSpecifier.Builder(session as PublishDiscoverySession)
            }
            builder.setPskPassphrase(nanPassphrase).build()
        } else {
            // API 26-28: only peer-to-peer specifier available.
            // peerHandle is always non-null here because startHostNanDataPath guards at Q+.
            @Suppress("DEPRECATION")
            session.createNetworkSpecifierPassphrase(peerHandle!!, nanPassphrase)
        }
    }

    private fun extractPeerIpv6FromCaps(nc: NetworkCapabilities) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && nanPeerIpv6 == null) {
            @Suppress("DEPRECATION")
            val nanInfo = nc.transportInfo as? WifiAwareNetworkInfo
            val ip = nanInfo?.peerIpv6Addr?.hostAddress
            if (ip != null) { nanPeerIpv6 = ip; emitState() }
        }
    }

    private fun extractLocalNanIpv6(props: LinkProperties) {
        if (nanLocalIpv6 != null) return
        val addr = props.linkAddresses
            .mapNotNull { it.address as? Inet6Address }
            .firstOrNull { it.isLinkLocalAddress }
            ?.hostAddress
        if (addr != null) { nanLocalIpv6 = addr; emitState() }
    }

    // ─── NAN UDP socket ───────────────────────────────────────────────────────

    private fun startNanSocket(network: Network) {
        try {
            val socket = DatagramSocket(null)
            socket.reuseAddress = true
            socket.soTimeout = 2000
            socket.bind(InetSocketAddress(NAN_PORT))
            network.bindSocket(socket)
            nanSocket = socket

            nanSendThread = HandlerThread("crowd-nan-send").apply {
                start()
                nanSendHandler = Handler(looper)
            }

            Thread {
                val buf = ByteArray(4096)
                while (nanSocket != null && !socket.isClosed) {
                    try {
                        val pkt = DatagramPacket(buf, buf.size)
                        socket.receive(pkt)
                        val data = buf.copyOf(pkt.length)
                        val src = pkt.address?.hostAddress ?: ""
                        val srcPort = pkt.port
                        mainHandler.post {
                            dataEventSink?.success(mapOf(
                                "type" to "nanUdp",
                                "bytes" to data,
                                "address" to src,
                                "port" to srcPort,
                            ))
                        }
                    } catch (_: java.net.SocketTimeoutException) {
                        // 2-second receive timeout — no data yet, keep looping.
                        // Do NOT break: this fires every 2s when idle (e.g. host paused).
                        continue
                    } catch (_: Exception) { break }
                }
            }.apply { isDaemon = true; start() }

            Log.i("WifiAware", "NAN socket started on port $NAN_PORT")
            emitState()
        } catch (e: Exception) {
            Log.e("WifiAware", "NAN socket failed: ${e.message}")
            lastError = "dataPathFailed"; emitState()
        }
    }

    private fun stopNanSocket() {
        // Handler first: a queued send must not reach a closed socket.
        nanSendHandler = null
        nanSendThread?.quitSafely()
        nanSendThread = null
        nanAddrCache.clear()
        nanSocket?.close()
        nanSocket = null
        nanLocalIpv6 = null
        nanPeerIpv6 = null
        nanClientIpv6Map.clear()
    }

    private fun sendNanUdp(bytes: ByteArray, targetIp: String, port: Int) {
        val socket = nanSocket ?: return
        // Only accept literal IPv6 addresses (NAN peers are always link-local fe80::/10).
        // Reject anything that looks like a hostname to prevent DNS lookups.
        if (!targetIp.contains(':') || targetIp.contains(' ') || targetIp.contains('/')) {
            Log.w("WifiAware", "sendNanUdp: rejected non-IPv6 target '$targetIp'")
            return
        }
        // Resolve once per peer, not once per packet. The string is a literal
        // address (checked above), so this never touches DNS, but it still
        // parses and allocates an Inet6Address on every call — and at 30 Hz to
        // 8 clients that is 240 of them a second.
        val addr = nanAddrCache.getOrPut(targetIp) {
            try {
                InetAddress.getByName(targetIp)
            } catch (e: Exception) {
                Log.w("WifiAware", "sendNanUdp: unparseable target '$targetIp'")
                return
            }
        }
        // OFF the platform thread. A MethodChannel handler runs on the Android
        // main thread, which is also where Flutter's Choreographer callback
        // sits, so every blocking sendto() here delays vsync delivery to the
        // Flutter UI thread. The Dart side is already fire-and-forget
        // (sendNanDataNoWait does not await), so nothing observes the return.
        val h = nanSendHandler ?: run {
            // No sender thread (socket came up before this code, or is closing):
            // send inline rather than drop the packet.
            trySend(socket, bytes, addr, port); return
        }
        h.post { trySend(socket, bytes, addr, port) }
    }

    private fun trySend(socket: DatagramSocket, bytes: ByteArray, addr: InetAddress, port: Int) {
        try {
            socket.send(DatagramPacket(bytes, bytes.size, addr, port))
        } catch (e: Exception) {
            Log.w("WifiAware", "NAN UDP send failed: ${e.message}")
        }
    }

    // ─── Sprint 5: mDNS bridge via NsdManager ─────────────────────────────────
    // Enables Android↔iOS discovery on WiFi networks (no internet needed).
    // Android publishes "_crowd-sync._udp" so iOS NWBrowser finds it.
    // Android subscribes to "_crowd-sync._udp" so it finds iOS hosts.

    private fun startNsdRegistration(serviceInfo: String?) {
        stopNsdRegistration()
        val nm = context.getSystemService(Context.NSD_SERVICE) as? NsdManager ?: return
        nsdManager = nm

        @Suppress("DEPRECATION")
        val nsdInfo = NsdServiceInfo().also { info ->
            info.serviceName = "CrowdSync"
            info.serviceType = NSD_SERVICE_TYPE
            info.port = NSD_PORT
            if (serviceInfo != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
                try { info.setAttribute("info", serviceInfo) } catch (_: Exception) {}
            }
        }

        val listener = object : NsdManager.RegistrationListener {
            override fun onServiceRegistered(info: NsdServiceInfo) {
                Log.i("WifiAware", "mDNS registered: ${info.serviceName}")
            }
            override fun onRegistrationFailed(info: NsdServiceInfo, err: Int) {
                Log.w("WifiAware", "mDNS registration failed: $err")
            }
            override fun onServiceUnregistered(info: NsdServiceInfo) {}
            override fun onUnregistrationFailed(info: NsdServiceInfo, err: Int) {}
        }
        nsdRegistrationListener = listener

        try {
            nm.registerService(nsdInfo, NsdManager.PROTOCOL_DNS_SD, listener)
        } catch (e: Exception) {
            Log.w("WifiAware", "mDNS registerService error: ${e.message}")
        }
    }

    private fun startNsdDiscovery() {
        stopNsdDiscovery()
        val nm = context.getSystemService(Context.NSD_SERVICE) as? NsdManager ?: return
        nsdManager = nm

        val listener = object : NsdManager.DiscoveryListener {
            override fun onDiscoveryStarted(type: String) {
                Log.i("WifiAware", "mDNS discovery started for $type")
            }
            override fun onDiscoveryStopped(type: String) {}
            override fun onStartDiscoveryFailed(type: String, err: Int) {
                Log.w("WifiAware", "mDNS discovery start failed: $err")
            }
            override fun onStopDiscoveryFailed(type: String, err: Int) {}
            override fun onServiceLost(info: NsdServiceInfo) {
                resolvedNsdPeers.remove(info.serviceName)
                Log.d("WifiAware", "mDNS peer lost: ${info.serviceName}")
            }
            override fun onServiceFound(info: NsdServiceInfo) {
                if (!info.serviceType.contains("crowd-sync")) return
                resolveWithRetry(nm, info, 0)
            }
        }
        nsdDiscoveryListener = listener

        try {
            nm.discoverServices(NSD_SERVICE_TYPE, NsdManager.PROTOCOL_DNS_SD, listener)
        } catch (e: Exception) {
            Log.w("WifiAware", "mDNS discoverServices error: ${e.message}")
        }
    }

    // Retry resolve up to 3 times on FAILURE_ALREADY_ACTIVE (NsdManager only allows
    // one concurrent resolve). 500 ms between retries gives the previous resolve time to finish.
    private fun resolveWithRetry(nm: NsdManager, info: NsdServiceInfo, attempt: Int) {
        if (attempt >= 3) {
            Log.w("WifiAware", "mDNS resolve gave up after 3 attempts: ${info.serviceName}")
            return
        }
        try {
            @Suppress("DEPRECATION")
            nm.resolveService(info, object : NsdManager.ResolveListener {
                override fun onResolveFailed(i: NsdServiceInfo, err: Int) {
                    if (err == NsdManager.FAILURE_ALREADY_ACTIVE) {
                        Log.d("WifiAware", "mDNS resolve busy (attempt $attempt), retrying")
                        mainHandler.postDelayed({ resolveWithRetry(nm, info, attempt + 1) }, 500)
                    } else {
                        Log.d("WifiAware", "mDNS resolve failed: $err")
                    }
                }
                override fun onServiceResolved(i: NsdServiceInfo) {
                    val ip = i.host?.hostAddress ?: return
                    if (ip.startsWith("127.") || ip == "::1") return

                    val serviceInfoStr = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
                        try { i.attributes["info"]?.let { String(it) } } catch (_: Exception) { null }
                    } else null

                    resolvedNsdPeers[i.serviceName] = ip
                    Log.i("WifiAware", "mDNS peer resolved: $ip — ${i.serviceName}")

                    mainHandler.post {
                        dataEventSink?.success(mapOf(
                            "type" to "mdnsRoom",
                            "hostIp" to ip,
                            "port" to 4444,
                            "serviceInfo" to serviceInfoStr,
                            "serviceName" to i.serviceName,
                        ))
                    }
                }
            })
        } catch (e: Exception) {
            Log.d("WifiAware", "mDNS resolveService threw (attempt $attempt): ${e.message}")
            mainHandler.postDelayed({ resolveWithRetry(nm, info, attempt + 1) }, 500)
        }
    }

    private fun stopNsdRegistration() {
        nsdRegistrationListener?.let {
            try { nsdManager?.unregisterService(it) } catch (_: Exception) {}
        }
        nsdRegistrationListener = null
    }

    private fun stopNsdDiscovery() {
        nsdDiscoveryListener?.let {
            try { nsdManager?.stopServiceDiscovery(it) } catch (_: Exception) {}
        }
        nsdDiscoveryListener = null
        resolvedNsdPeers.clear()
    }

    // ─── Disconnect ───────────────────────────────────────────────────────────

    private fun disconnectNan() {
        val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        clientNanCallback?.let { try { cm.unregisterNetworkCallback(it) } catch (_: Exception) {} }
        hostNanCallback?.let { try { cm.unregisterNetworkCallback(it) } catch (_: Exception) {} }
        clientNanCallback = null; hostNanCallback = null
        connectedPeer = null; stopNanSocket(); emitState()
    }

    // ─── State ────────────────────────────────────────────────────────────────

    private fun buildStateMap(): Map<String, Any?> = mapOf(
        "isSupported"       to isWifiAwareSupported(),
        "isAvailable"       to isWifiAwareAvailable(),
        "isEnabled"         to (wifiAwareSession != null),
        "isPublishing"      to isPublishing,
        "isSubscribing"     to isSubscribing,
        "peers"             to discoveredPeers.values.toList(),
        "connectedPeer"     to connectedPeer,
        "lastError"         to lastError,
        "nanLocalIpv6"      to nanLocalIpv6,
        "nanPeerIpv6"       to nanPeerIpv6,
        "nanClientIpv6List" to nanClientIpv6Map.values.toList(),
        "nanReady"          to (nanSocket != null),
    )

    /// (chip maximum, currently free) NAN data paths; null where the API level
    /// lacks the call or on error. The chip limit is what caps no-router group
    /// size — log it rather than guess (~4–8 in old comments, never measured).
    /// Each call is gated on its own API level: on API 31–32 the API 33 getter
    /// throws NoSuchMethodError, an Error that `catch (Exception)` lets through.
    /// Logged only (two binder calls); nothing in Dart reads it yet.
    private fun dataPathCapacity(): Pair<Int?, Int?> {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return null to null
        val mgr = context.getSystemService(Context.WIFI_AWARE_SERVICE) as? WifiAwareManager
            ?: return null to null
        val max = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            try { mgr.characteristics?.numberOfSupportedDataPaths } catch (_: Exception) { null }
        } else null
        val free = try { mgr.availableAwareResources?.availableDataPathsCount } catch (_: Exception) { null }
        return max to free
    }

    private fun logDataPathCapacity(where: String) {
        val (max, free) = dataPathCapacity()
        Log.i("WifiAware", "data paths ($where): max=$max free=$free clients=${nanClientIpv6Map.size}")
    }

    private fun emitState() {
        val state = buildStateMap()
        mainHandler.post { stateEventSink?.success(state) }
    }

    private fun cleanup() {
        // A publish/subscribe still pending must not come alive after a stop.
        publishGen++; subscribeGen++
        stopNsdRegistration()
        stopNsdDiscovery()
        disconnectNan()
        publishSession?.close(); subscribeSession?.close(); wifiAwareSession?.close()
        publishSession = null; subscribeSession = null; wifiAwareSession = null
        connectedPeer = null; isPublishing = false; isSubscribing = false
        discoveredPeers.clear(); peerHandles.clear(); lastError = null
        pendingConnectPeerIds.clear()
    }
}
