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
import android.net.wifi.ScanResult
import android.net.wifi.aware.*
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.os.Process
import androidx.core.content.ContextCompat
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.Inet6Address
import java.net.InetSocketAddress
import android.util.Log
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicInteger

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
    private var workerThread: HandlerThread? = null
    private var workerHandler: Handler? = null

    private fun ensureWorkerHandler(): Handler {
        workerHandler?.let { return it }
        val t = HandlerThread("CrowdWifiAware").apply { start() }
        workerThread = t
        return Handler(t.looper).also { workerHandler = it }
    }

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
    private var lastError: String? = null

    // Listens for ACTION_WIFI_AWARE_STATE_CHANGED so the Dart layer is notified
    // (via the state EventChannel) when Wi-Fi Aware becomes available again —
    // e.g. the user re-enables Wi-Fi mid-session. attach() fails hard while the
    // radio is off and never retries on its own, so Dart re-attaches on this.
    private var awareStateReceiver: BroadcastReceiver? = null

    // NAN data path (UDP over NAN, API 29+): one link per peer, requested only
    // by Dart's `connect` (issue 12). A link is "pending" until it has both a
    // socket and the peer's IPv6, "live" after. Main thread only; the receive
    // thread reads nothing but its own socket.
    private class NanLink(val peerId: String) {
        var callback: ConnectivityManager.NetworkCallback? = null
        @Volatile var socket: DatagramSocket? = null
        var peerIp: String? = null          // IPv6 literal without %scope
        var peerAddr: Inet6Address? = null  // as reported, scope intact
        val isLive get() = socket != null && peerIp != null
    }
    private val links = HashMap<String, NanLink>()

    // One sender thread for all links — see sendToLink for why the syscall
    // does not belong on the platform thread. Lazy; stopped with the last link.
    private var nanSendThread: HandlerThread? = null
    private var nanSendHandler: Handler? = null
    private var nanLocalIpv6: String? = null

    // NAN message sequence counter
    private val nanMsgId = AtomicInteger(0)

    // ─── Sprint 5: mDNS bridge (NsdManager) ──────────────────────────────────
    private var nsdManager: NsdManager? = null
    private var nsdRegistrationListener: NsdManager.RegistrationListener? = null
    // issue-110: the TXT payload set by `startMdnsHost` (it carries the host's
    // LAN IPv4). A later NAN publish must not replace it with the NAN payload.
    private var mdnsHostInfo: String? = null
    private var nsdDiscoveryListener: NsdManager.DiscoveryListener? = null
    private val resolvedNsdPeers = ConcurrentHashMap<String, String>()  // serviceName → hostIp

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
        ensureWorkerHandler()
        registerAwareStateReceiver()
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        stateEventSink = null
        dataEventSink = null
        unregisterAwareStateReceiver()
        cleanup()
        val t = workerThread
        val h = workerHandler
        workerHandler = null
        workerThread = null
        if (h != null && t != null) {
            h.post { t.quitSafely() }
        }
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
                    // Check HAL availability off the UI thread so a dead radio driver
                    // never stalls broadcasts on the main thread.
                    ensureWorkerHandler().post {
                        val available = isWifiAwareAvailable()
                        mainHandler.post {
                            // Radio toggled. If it went off, drop the stale session so the
                            // next attach starts clean; either way push state to Dart.
                            if (!available && wifiAwareSession != null) {
                                // cleanup() clears lastError, so set the marker AFTER it
                                // or Dart never sees why the session dropped.
                                cleanup()
                                lastError = "wifiOff"
                            }
                            emitState()
                        }
                    }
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
            "isSupported" -> ensureWorkerHandler().post {
                val supported = isWifiAwareSupported()
                mainHandler.post { result.success(supported) }
            }
            "isAvailable" -> ensureWorkerHandler().post {
                val available = isWifiAwareAvailable()
                mainHandler.post { result.success(available) }
            }
            "getState" -> ensureWorkerHandler().post {
                val supported = isWifiAwareSupported()
                val available = isWifiAwareAvailable()
                val pairing = isAwarePairingSupported()
                mainHandler.post { result.success(buildStateMap(supported, available, pairing)) }
            }
            "start"       -> startSession(result)
            "stop"        -> { cleanup(); emitState(); result.success(true) }

            "publish" -> {
                val serviceName = call.argument<String>("serviceName") ?: ""
                val serviceInfo = call.argument<String>("serviceInfo")
                val instantMode = call.argument<Boolean>("instantMode") ?: false
                publish(serviceName, serviceInfo, instantMode, result)
            }
            // issue-110: Bonjour/NSD bridge without Wi-Fi Aware, so a phone
            // without NAN (or with NAN off) is still visible to an iPhone on
            // the same LAN. `stop` (cleanup) ends both.
            "startMdnsHost" -> {
                mdnsHostInfo = call.argument<String>("serviceInfo")
                startNsdRegistration(mdnsHostInfo)
                result.success(true)
            }
            "startMdnsBrowse" -> {
                startNsdDiscovery()
                result.success(true)
            }
            "subscribe" -> {
                val serviceName = call.argument<String>("serviceName") ?: ""
                val instantMode = call.argument<Boolean>("instantMode") ?: false
                subscribe(serviceName, instantMode, result)
            }
            "connect" -> {
                val peerId = call.argument<String>("peerId") ?: ""
                val roomId = call.argument<String>("roomId") ?: ""
                connect(peerId, roomId, result)
            }
            "disconnect" -> {
                val peerId = call.argument<String>("peerId")
                if (peerId != null) { closeLink(peerId); emitState() } else disconnectNan()
                result.success(null)
            }

            "sendNanData" -> {
                val bytes    = call.argument<ByteArray>("bytes") ?: ByteArray(0)
                val targetIp = call.argument<String>("targetIp") ?: ""
                val port     = call.argument<Int>("port") ?: NAN_PORT
                if (bytes.isNotEmpty() && targetIp.isNotEmpty()) sendNanUdp(bytes, targetIp, port)
                result.success(null)
            }
            "sendNanDataAll" -> {
                val bytes = call.argument<ByteArray>("bytes") ?: ByteArray(0)
                val port  = call.argument<Int>("port") ?: NAN_PORT
                if (bytes.isNotEmpty()) for (link in links.values) sendToLink(link, bytes, port)
                result.success(null)
            }
            "sendNanMessage" -> {
                val peerId = call.argument<String>("peerId") ?: ""
                val bytes  = call.argument<ByteArray>("bytes") ?: ByteArray(0)
                if (peerId.isNotEmpty() && bytes.isNotEmpty()) sendNanMessage(peerId, bytes)
                result.success(null)
            }
            "sendNanMessageMany" -> {
                val peerIds = call.argument<List<*>>("peerIds")?.filterIsInstance<String>() ?: emptyList()
                val bytes   = call.argument<ByteArray>("bytes") ?: ByteArray(0)
                if (bytes.isNotEmpty()) for (id in peerIds) sendNanMessage(id, bytes)
                result.success(null)
            }
            "getNanClientAddresses" ->
                result.success(links.values.filter { it.isLive }.mapNotNull { it.peerIp })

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
        return try {
            context.packageManager.hasSystemFeature(PackageManager.FEATURE_WIFI_AWARE)
        } catch (_: Throwable) {
            false
        }
    }

    /// Runtime availability: hardware supports NAN AND the Wi-Fi radio is on.
    /// WifiAwareManager.isAvailable() returns false while Wi-Fi is switched off,
    /// even though NAN does not need an access point.
    private fun isWifiAwareAvailable(): Boolean {
        if (!isWifiAwareSupported()) return false
        return try {
            val mgr = context.getSystemService(Context.WIFI_AWARE_SERVICE) as? WifiAwareManager
                ?: return false
            mgr.isAvailable
        } catch (_: Throwable) {
            false
        }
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
        if (wifiAwareSession != null) { result.success(true); return }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) { result.success(false); return }

        ensureWorkerHandler().post {
            val supported = isWifiAwareSupported()
            if (!supported) {
                mainHandler.post {
                    lastError = "notSupported"; emitState(); result.success(false)
                }
                return@post
            }
            if (!hasRequiredPermissions()) {
                mainHandler.post {
                    lastError = "permissionDenied"; emitState(); result.success(false)
                }
                return@post
            }
            // Radio off → attach() would just hit onAttachFailed. Report a distinct,
            // actionable error so the UI can tell the user to turn Wi-Fi on.
            if (!isWifiAwareAvailable()) {
                mainHandler.post {
                    lastError = "wifiOff"; emitState(); result.success(false)
                }
                return@post
            }

            val mgr = try {
                context.getSystemService(Context.WIFI_AWARE_SERVICE) as? WifiAwareManager
            } catch (_: Throwable) { null }
            if (mgr == null) {
                mainHandler.post {
                    lastError = "notSupported"; emitState(); result.success(false)
                }
                return@post
            }

            try {
                mgr.attach(object : AttachCallback() {
                    override fun onAttached(session: WifiAwareSession) {
                        // Dart times out after 5 s and calls start again, so two
                        // attaches can be in flight. Keep the first, close the rest.
                        if (wifiAwareSession != null) {
                            try { session.close() } catch (_: Throwable) {}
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
            } catch (_: SecurityException) {
                mainHandler.post {
                    lastError = "permissionDenied"; emitState(); result.success(false)
                }
            } catch (t: Throwable) {
                Log.w("WifiAware", "attach failed: ${t.javaClass.simpleName} ${t.message}")
                mainHandler.post {
                    lastError = "attachFailed"; emitState(); result.success(false)
                }
            }
        }
    }

    // ─── Publish (host) ───────────────────────────────────────────────────────

    private fun publish(
        serviceName: String,
        serviceInfo: String?,
        instantMode: Boolean,
        result: MethodChannel.Result,
    ) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) { result.success(false); return }
        val session = wifiAwareSession ?: run { lastError = "sessionFailed"; emitState(); result.success(false); return }

        val configBuilder = PublishConfig.Builder()
            .setServiceName(serviceName)
            .setPublishType(PublishConfig.PUBLISH_TYPE_UNSOLICITED)
        if (serviceInfo != null) configBuilder.setServiceSpecificInfo(serviceInfo.toByteArray())
        if (instantMode && Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            try {
                configBuilder.setInstantCommunicationModeEnabled(true, ScanResult.WIFI_BAND_24_GHZ)
            } catch (_: Exception) {}
        }

        // A second publish (re-publish on Wi-Fi recovery) must replace the first,
        // not run beside it: two live sessions advertise the room twice and leak
        // the old one. The generation makes every callback of a replaced
        // session, started or still pending, a no-op.
        // Links were built on the sessions closed below and their peer ids
        // (handle hashes) may repeat in the new one — a stale link would make
        // `connect` a no-op.
        closeAllLinks()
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
                    // No data path here: Dart requests one per guest via `connect`.
                    // Sprint 5: also register via mDNS for Android↔iOS interop on WiFi
                    startNsdRegistration(mdnsHostInfo ?: serviceInfo)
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
                    publishSession = null; isPublishing = false; disconnectNan()
                }
            }, mainHandler)
            result.success(true)
        } catch (e: SecurityException) {
            lastError = "permissionDenied"; emitState(); result.success(false)
        }
    }

    // ─── Subscribe (client) ───────────────────────────────────────────────────

    private fun subscribe(
        serviceName: String,
        instantMode: Boolean,
        result: MethodChannel.Result,
    ) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) { result.success(false); return }
        val session = wifiAwareSession ?: run { lastError = "sessionFailed"; emitState(); result.success(false); return }

        val configBuilder = SubscribeConfig.Builder()
            .setServiceName(serviceName)
            .setSubscribeType(SubscribeConfig.SUBSCRIBE_TYPE_PASSIVE)
        if (instantMode && Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            try {
                configBuilder.setInstantCommunicationModeEnabled(true, ScanResult.WIFI_BAND_24_GHZ)
            } catch (_: Exception) {}
        }
        val config = configBuilder.build()

        // Same replace-not-duplicate rule as publish(), links included.
        closeAllLinks()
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
                    // No data path here: Dart calls `connect` after JOIN_ACK.
                    registerPeer(peerHandle, serviceSpecificInfo)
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
                    subscribeSession = null; isSubscribing = false; disconnectNan()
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
        discoveredPeers[peerId] = mapOf(
            "id" to peerId,
            "serviceInfo" to serviceSpecificInfo?.let { String(it) },
            "discoveredAt" to System.currentTimeMillis(),
        )
        emitState()
    }

    private fun forwardNanMessage(peerHandle: PeerHandle, message: ByteArray) {
        val rxMs = System.currentTimeMillis()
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
                "rxMs" to rxMs,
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

    // ─── NAN data path (API 29+, per peer, Dart-gated) ────────────────────────
    // Native never starts a data path on its own (issue 12): Dart calls
    // `connect` per peer while `nan_data_path_enabled` is on. A peer without a
    // link keeps talking over NAN messages.

    /// Replies at once: true = request issued (or a link already exists),
    /// false = no data path for this peer. The outcome arrives via state
    /// (`nanLinkedPeerIds`), never as a late reply.
    private fun connect(peerId: String, roomId: String, result: MethodChannel.Result) {
        if (links.containsKey(peerId)) { result.success(true); return }
        // Below Q there is no WifiAwareNetworkInfo, so no per-peer IPv6 to send to.
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) { result.success(false); return }
        val peerHandle = peerHandles[peerId]
        // Empty roomId would give every room the same PSK.
        if (peerHandle == null || roomId.isEmpty()) { result.success(false); return }
        // Host = responder on its publish session, guest = initiator on its
        // subscribe session; the specifier builder takes the role from the type.
        val pub = publishSession
        val session: DiscoverySession = pub ?: subscribeSession
            ?: run { result.success(false); return }
        if (pub != null && dataPathCapacity().second == 0) {
            Log.i("WifiAware", "connect $peerId: no free data path, peer stays on NAN messages")
            result.success(false); return
        }
        val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
            ?: run { result.success(false); return }

        val link = NanLink(peerId)
        val cb = object : ConnectivityManager.NetworkCallback() {
            override fun onCapabilitiesChanged(network: Network, nc: NetworkCapabilities) {
                if (links[peerId] !== link) return
                try {
                    val addr = (nc.transportInfo as? WifiAwareNetworkInfo)?.peerIpv6Addr ?: return
                    val ip = addr.hostAddress?.substringBefore('%') ?: return
                    if (ip == link.peerIp) return
                    link.peerAddr = addr; link.peerIp = ip; emitState()
                } catch (e: Exception) {
                    Log.w("WifiAware", "link $peerId caps: ${e.message}")
                }
            }
            override fun onLinkPropertiesChanged(network: Network, props: LinkProperties) {
                if (links[peerId] !== link) return
                try {
                    extractLocalNanIpv6(props)
                    if (link.socket == null) openLinkSocket(link, network, props)
                } catch (e: Exception) {
                    Log.w("WifiAware", "link $peerId props: ${e.message}")
                }
            }
            override fun onUnavailable() {
                if (links[peerId] !== link) return
                Log.i("WifiAware", "link $peerId unavailable (timeout or refused)")
                closeLink(peerId); emitState()
            }
            override fun onLost(network: Network) {
                if (links[peerId] !== link) return
                Log.i("WifiAware", "link $peerId lost")
                closeLink(peerId); emitState()
            }
        }
        link.callback = cb
        links[peerId] = link
        try {
            val spec = WifiAwareNetworkSpecifier.Builder(session, peerHandle)
                .setPskPassphrase("crowd_${roomId.take(12)}_nan")
                .build()
            val req = NetworkRequest.Builder()
                .addTransportType(NetworkCapabilities.TRANSPORT_WIFI_AWARE)
                .setNetworkSpecifier(spec)
                .build()
            cm.requestNetwork(req, cb, mainHandler, 15_000)
            result.success(true)
        } catch (e: Exception) {
            // SecurityException (no CHANGE_NETWORK_STATE), IAE/ISE from the builder.
            Log.w("WifiAware", "connect $peerId: requestNetwork failed: ${e.message}")
            link.callback = null  // never registered
            closeLink(peerId)
            result.success(false)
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

    // ─── NAN UDP sockets ──────────────────────────────────────────────────────

    private fun openLinkSocket(link: NanLink, network: Network, props: LinkProperties) {
        // One socket per link, all on NAN_PORT: links may share one aware_data
        // interface, hence reuseAddress.
        var socket: DatagramSocket? = null
        try {
            socket = DatagramSocket(null)
            socket.reuseAddress = true
            socket.soTimeout = 2000
            try {
                // IPTOS_LOWDELAY (0x10) | DSCP Expedited Forwarding (0xB8 / 46 << 2):
                // Maps socket packets to 802.11e WMM AC_VO (Voice queue) on Wi-Fi chipsets.
                socket.trafficClass = 0xB8
                socket.receiveBufferSize = 65536
                socket.sendBufferSize = 65536
            } catch (e: Exception) {
                Log.w("WifiAware", "failed to set socket QoS options: ${e.message}")
            }
            socket.bind(InetSocketAddress(NAN_PORT))
            network.bindSocket(socket)
        } catch (e: Exception) {
            Log.e("WifiAware", "link ${link.peerId}: socket failed: ${e.message}")
            try { socket?.close() } catch (_: Exception) {}
            closeLink(link.peerId); emitState()
            return
        }
        val s = socket!!
        link.socket = s

        Thread({
            try {
                Process.setThreadPriority(Process.THREAD_PRIORITY_MORE_FAVORABLE)
            } catch (_: Exception) {}
            val buf = ByteArray(4096)
            while (!s.isClosed) {
                try {
                    val pkt = DatagramPacket(buf, buf.size)
                    s.receive(pkt)
                    val rxMs = System.currentTimeMillis()
                    val data = buf.copyOf(pkt.length)
                    val src = pkt.address?.hostAddress?.substringBefore('%') ?: ""
                    val srcPort = pkt.port
                    mainHandler.post {
                        // On a shared interface the kernel may hand one peer's
                        // packet to another link's socket: attribute by source.
                        val from = links.values.firstOrNull { it.peerIp == src }?.peerId
                            ?: link.peerId
                        dataEventSink?.success(mapOf(
                            "type" to "nanUdp",
                            "bytes" to data,
                            "address" to src,
                            "port" to srcPort,
                            "peerId" to from,
                            "rxMs" to rxMs,
                        ))
                    }
                } catch (_: java.net.SocketTimeoutException) {
                    // 2 s idle timeout — keep looping (host may simply be paused).
                    continue
                } catch (_: Exception) { break }  // closed by closeLink
            }
        }, "crowd-nan-rx").apply { isDaemon = true; start() }

        val (max, free) = dataPathCapacity()
        Log.i("WifiAware", "link ${link.peerId}: socket on ${props.interfaceName}:$NAN_PORT " +
            "links=${links.size} max=$max free=$free")
        emitState()
    }

    /// Unregisters and closes one link; the caller emits state.
    private fun closeLink(peerId: String) {
        val link = links.remove(peerId) ?: return
        link.callback?.let { cb ->
            val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
            try { cm?.unregisterNetworkCallback(cb) } catch (_: Exception) {}
        }
        link.socket?.close()  // ends its receive thread
        link.socket = null
        if (links.isEmpty()) {
            nanSendHandler = null
            nanSendThread?.quitSafely()
            nanSendThread = null
            nanLocalIpv6 = null
        }
    }

    private fun closeAllLinks() {
        for (id in links.keys.toList()) closeLink(id)
    }

    private fun sendNanUdp(bytes: ByteArray, targetIp: String, port: Int) {
        // Only accept literal IPv6 addresses (NAN peers are always link-local fe80::/10).
        // Reject anything that looks like a hostname to prevent DNS lookups.
        if (!targetIp.contains(':') || targetIp.contains(' ') || targetIp.contains('/')) {
            Log.w("WifiAware", "sendNanUdp: rejected non-IPv6 target '$targetIp'")
            return
        }
        val ip = targetIp.substringBefore('%')
        val link = links.values.firstOrNull { it.peerIp == ip } ?: return
        sendToLink(link, bytes, port)
    }

    private fun sendToLink(link: NanLink, bytes: ByteArray, port: Int) {
        val socket = link.socket ?: return
        val addr = link.peerAddr ?: return
        // OFF the platform thread. A MethodChannel handler runs on the Android
        // main thread, which is also where Flutter's Choreographer callback
        // sits, so every blocking sendto() here delays vsync delivery to the
        // Flutter UI thread. The Dart side is fire-and-forget.
        val h = nanSendHandler ?: HandlerThread(
            "crowd-nan-send",
            Process.THREAD_PRIORITY_MORE_FAVORABLE,
        ).let { t ->
            t.start()
            nanSendThread = t
            Handler(t.looper).also { nanSendHandler = it }
        }
        h.post {
            if (socket.isClosed) return@post
            try {
                socket.send(DatagramPacket(bytes, bytes.size, addr, port))
            } catch (e: Exception) {
                Log.w("WifiAware", "NAN UDP send failed: ${e.message}")
            }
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

    private fun disconnectNan() { closeAllLinks(); emitState() }

    // ─── State ────────────────────────────────────────────────────────────────

    private fun buildStateMap(
        supported: Boolean = isWifiAwareSupported(),
        available: Boolean = isWifiAwareAvailable(),
        pairingSupported: Boolean = isAwarePairingSupported(),
    ): Map<String, Any?> {
        // Host: links go to guests. Guest: its link goes to the host.
        val host = publishSession != null
        val live = links.values.filter { it.isLive }
        val ips = live.mapNotNull { it.peerIp }
        return mapOf(
            "isSupported"               to supported,
            "isAvailable"               to available,
            "isAwarePairingSupported"   to pairingSupported,
            "isEnabled"                 to (wifiAwareSession != null),
            "isPublishing"              to isPublishing,
            "isSubscribing"             to isSubscribing,
            "peers"                     to discoveredPeers.values.toList(),
            "connectedPeer"             to if (host) null else live.firstOrNull()?.let { discoveredPeers[it.peerId] },
            "lastError"                 to lastError,
            "nanLocalIpv6"              to nanLocalIpv6,
            "nanPeerIpv6"               to if (host) null else ips.firstOrNull(),
            "nanClientIpv6List"         to if (host) ips else emptyList(),
            "nanReady"                  to live.isNotEmpty(),
            "nanLinkedPeerIds"          to live.map { it.peerId },
        )
    }

    /// Wi-Fi Aware Pairing (NAN 4.0 / API 34+): whether the hardware/chipset supports
    /// secure Aware Pairing. Gated on API 34; caught broadly to handle OEM driver quirks.
    private fun isAwarePairingSupported(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.UPSIDE_DOWN_CAKE) return false
        return try {
            val mgr = context.getSystemService(Context.WIFI_AWARE_SERVICE) as? WifiAwareManager
                ?: return false
            mgr.characteristics?.isAwarePairingSupported ?: false
        } catch (_: Throwable) {
            false
        }
    }

    /// (chip maximum, currently free) NAN data paths; null where the API level
    /// lacks the call or on error. The chip limit is what caps no-router group
    /// size — log it rather than guess (~4–8 in old comments, never measured).
    /// Each call is gated on its own API level: on API 31–32 the API 33 getter
    /// throws NoSuchMethodError, an Error that `catch (Exception)` lets through.
    /// Logged only (two binder calls); nothing in Dart reads it yet.
    private fun dataPathCapacity(): Pair<Int?, Int?> {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return null to null
        val mgr = try {
            context.getSystemService(Context.WIFI_AWARE_SERVICE) as? WifiAwareManager
        } catch (_: Throwable) { null } ?: return null to null
        val max = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            try { mgr.characteristics?.numberOfSupportedDataPaths } catch (_: Throwable) { null }
        } else null
        val free = try { mgr.availableAwareResources?.availableDataPathsCount } catch (_: Throwable) { null }
        return max to free
    }

    private fun logDataPathCapacity(where: String) {
        val (max, free) = dataPathCapacity()
        Log.i("WifiAware", "data paths ($where): max=$max free=$free links=${links.size}")
    }

    private fun emitState() {
        val sink = stateEventSink ?: return
        ensureWorkerHandler().post {
            val supported = isWifiAwareSupported()
            val available = isWifiAwareAvailable()
            val pairing = isAwarePairingSupported()
            mainHandler.post {
                if (stateEventSink === sink) {
                    val state = buildStateMap(supported, available, pairing)
                    sink.success(state)
                }
            }
        }
    }

    private fun cleanup() {
        // A publish/subscribe still pending must not come alive after a stop.
        publishGen++; subscribeGen++
        mdnsHostInfo = null
        stopNsdRegistration()
        stopNsdDiscovery()
        disconnectNan()
        val pub = publishSession
        val sub = subscribeSession
        val sess = wifiAwareSession
        publishSession = null; subscribeSession = null; wifiAwareSession = null
        isPublishing = false; isSubscribing = false
        discoveredPeers.clear(); peerHandles.clear(); lastError = null
        if (pub != null || sub != null || sess != null) {
            ensureWorkerHandler().post {
                try { pub?.close() } catch (_: Throwable) {}
                try { sub?.close() } catch (_: Throwable) {}
                try { sess?.close() } catch (_: Throwable) {}
            }
        }
    }
}
