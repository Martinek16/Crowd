package com.crowd.lightshow

import android.content.Context
import android.content.Intent
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.provider.Settings
import android.util.Log
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity: FlutterActivity() {
    private val PLATFORM_CHANNEL = "com.crowd.lightshow/platform"
    private val mainHandler = Handler(Looper.getMainLooper())
    private var wifiLockThread: HandlerThread? = null
    private var wifiLockHandler: Handler? = null

    // Accessed exclusively on wifiLockHandler to avoid blocking the UI thread
    // on devices with broken/stalled Wi-Fi HALs while remaining race-free.
    private var multicastLock: WifiManager.MulticastLock? = null
    private var lowLatencyLock: WifiManager.WifiLock? = null
    private var highPerfLock: WifiManager.WifiLock? = null
    /** What Dart asked for; held only while resumed (see onPause/onResume). */
    private var wifiLocksWanted = false
    private var resumed = false

    private var deviceStatePlugin: DeviceStatePlugin? = null
    private var clickPlayer: BeatClickPlayer? = null

    private fun ensureWifiLockHandler(): Handler {
        wifiLockHandler?.let { return it }
        val t = HandlerThread("CrowdWifiLock").apply { start() }
        wifiLockThread = t
        return Handler(t.looper).also { wifiLockHandler = it }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            window.isNavigationBarContrastEnforced = false
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        ensureWifiLockHandler()
        
        // Register AudioReactivePlugin
        flutterEngine.plugins.add(AudioReactivePlugin())

        // Register Device State, Audio State, Wi-Fi Aware, BLE plugins
        val dsp = DeviceStatePlugin()
        deviceStatePlugin = dsp
        flutterEngine.plugins.add(dsp)
        flutterEngine.plugins.add(AudioStatePlugin())
        flutterEngine.plugins.add(WifiAwarePlugin())
        flutterEngine.plugins.add(BlePlugin())

        // MethodChannel for platform specific features (MulticastLock, Torch)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, PLATFORM_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "acquireMulticastLock" -> {
                    val wifiLocks = call.argument<Boolean>("wifiLocks") ?: false
                    ensureWifiLockHandler().post {
                        val state = acquireMulticastLock(wifiLocks)
                        mainHandler.post { result.success(state) }
                    }
                }
                "setWifiLocks" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: false
                    ensureWifiLockHandler().post {
                        // Only while the multicast lock is held (a group screen is open).
                        val held = try { multicastLock?.isHeld == true } catch (_: Throwable) { false }
                        if (held) {
                            wifiLocksWanted = enabled
                            setWifiLocks(wifiLocksWanted && resumed)
                        }
                        val state = lockState()
                        mainHandler.post { result.success(state) }
                    }
                }
                "releaseMulticastLock" -> {
                    ensureWifiLockHandler().post {
                        releaseMulticastLock()
                        mainHandler.post { result.success(true) }
                    }
                }
                // Sync-quality click (issue-23, debug flag sync_click_enabled).
                "clickStart" -> {
                    clickPlayer?.stop()
                    val hz = (call.argument<Int>("toneHz") ?: 2000).coerceIn(200, 8000)
                    clickPlayer = BeatClickPlayer(hz)
                    result.success(clickPlayer?.start() == true)
                }
                "clickAt" -> {
                    val at = call.argument<Number>("atMs")?.toLong()
                    if (at != null) clickPlayer?.clickAt(at)
                    result.success(null)
                }
                "clickStop" -> {
                    val p = clickPlayer
                    p?.stop()
                    clickPlayer = null
                    result.success(mapOf(
                        "played" to (p?.played ?: 0),
                        "late" to (p?.late ?: 0),
                        "dead" to (p?.dead ?: false),
                    ))
                }
                "setTorch" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: false
                    result.success(setTorch(enabled))
                }
                "hasTorch" -> {
                    result.success(hasTorch())
                }
                "torchLevelSteps" -> {
                    result.success(torchLevelSteps())
                }
                "setTorchLevel" -> {
                    val level = call.argument<Double>("level") ?: 0.0
                    result.success(setTorchLevel(level))
                }
                "torchTelemetry" -> {
                    val reset = call.argument<Boolean>("reset") ?: false
                    result.success(collectTorchTelemetry(reset))
                }
                "lastTorchLatencyMs" -> {
                    result.success(takeLastTorchLatencyMs())
                }
                "openWifiSettings" -> {
                    startActivity(Intent(Settings.ACTION_WIFI_SETTINGS))
                    result.success(null)
                }
                "enableWifi" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                        // Android 10+: can't enable silently — show quick WiFi panel
                        startActivity(Intent(Settings.Panel.ACTION_WIFI))
                        result.success("panel")
                    } else {
                        // Android 9 and below: enable directly
                        val enabled = try {
                            @Suppress("DEPRECATION")
                            val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
                            @Suppress("DEPRECATION")
                            if (wm != null) { wm.isWifiEnabled = true; true } else false
                        } catch (t: Throwable) {
                            Log.w("Crowd", "enableWifi failed: ${t.javaClass.simpleName} ${t.message}")
                            false
                        }
                        result.success(if (enabled) "enabled" else "failed")
                    }
                }
                "currentSsid" -> {
                    ensureWifiLockHandler().post {
                        val ssid = currentSsid()
                        mainHandler.post { result.success(ssid) }
                    }
                }
                "isWifiEnabled" -> {
                    ensureWifiLockHandler().post {
                        val enabled = try {
                            val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
                            wm?.isWifiEnabled == true
                        } catch (t: Throwable) {
                            Log.w("Crowd", "isWifiEnabled failed: ${t.javaClass.simpleName} ${t.message}")
                            false
                        }
                        mainHandler.post { result.success(enabled) }
                    }
                }
                else -> {
                    result.notImplemented()
                }
            }
        }
    }

    /**
     * The name of the Wi-Fi network this phone is on, or null.
     *
     * Null is the normal answer, not an error: without the location permission
     * granted AND location services on, the system hands back the literal
     * "<unknown ssid>" rather than the name. The host status line says "On
     * Wi-Fi" in that case, so nothing depends on this succeeding.
     */
    @Suppress("DEPRECATION")
    private fun currentSsid(): String? {
        return try {
            val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
                ?: return null
            val name = (wm.connectionInfo?.ssid ?: return null).trim('"')
            if (name.isEmpty() || name == "<unknown ssid>") null else name
        } catch (e: Throwable) {
            Log.w("MainActivity", "currentSsid: ${e.javaClass.simpleName}")
            null
        }
    }

    /// Cached torch camera. Cleared on any failure so a camera that was taken
    /// by another app (or by our own capture) is re-picked next time.
    private var torchCameraId: String? = null

    // issue-128: torch lead latency telemetry (setTorch -> onTorchModeChanged)
    // and stuck-state counter. Pure observation; does not alter torch behaviour.
    private val torchTelLock = Any()
    private var torchCallback: CameraManager.TorchCallback? = null
    private var pendingTorchSentNs: Long = 0L
    private var pendingTorchWanted: Boolean = false
    private val torchLatenciesMs = ArrayList<Double>(64)
    private var lastMeasuredTorchLatencyMs: Double? = null
    private var torchStuckCount: Int = 0
    private var torchCallCount: Int = 0

    private fun ensureTorchCallback(cameraManager: CameraManager) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
        if (torchCallback != null) return
        val cb = object : CameraManager.TorchCallback() {
            override fun onTorchModeChanged(cameraId: String, enabled: Boolean) {
                val nowNs = System.nanoTime()
                synchronized(torchTelLock) {
                    if (cameraId != torchCameraId) return
                    val sent = pendingTorchSentNs
                    if (sent > 0L && enabled == pendingTorchWanted) {
                        val dtMs = (nowNs - sent) / 1_000_000.0
                        if (dtMs in 0.0..2000.0) {
                            lastMeasuredTorchLatencyMs = dtMs
                            if (torchLatenciesMs.size < 500) {
                                torchLatenciesMs.add(dtMs)
                            }
                        }
                        pendingTorchSentNs = 0L
                    }
                }
            }

            override fun onTorchModeUnavailable(cameraId: String) {
                synchronized(torchTelLock) {
                    if (cameraId == torchCameraId) {
                        torchStuckCount++
                        pendingTorchSentNs = 0L
                    }
                }
            }
        }
        try {
            cameraManager.registerTorchCallback(cb, mainHandler)
            torchCallback = cb
        } catch (_: Throwable) {
            // Telemetry only; never break torch control.
        }
    }

    private fun takeLastTorchLatencyMs(): Double? {
        synchronized(torchTelLock) {
            val v = lastMeasuredTorchLatencyMs
            lastMeasuredTorchLatencyMs = null
            return v
        }
    }

    private fun collectTorchTelemetry(reset: Boolean): Map<String, Any> {
        synchronized(torchTelLock) {
            val lats = ArrayList<Double>(torchLatenciesMs)
            val stuck = torchStuckCount
            val calls = torchCallCount
            if (reset) {
                torchLatenciesMs.clear()
                torchStuckCount = 0
                torchCallCount = 0
                pendingTorchSentNs = 0L
            }
            return mapOf(
                "latencies_ms" to lats,
                "stuck" to stuck,
                "calls" to calls,
            )
        }
    }

    /**
     * Drive the torch. Returns a status string, never a bare boolean: a silent
     * `false` is how this bug survived (see [pickTorchCameraId]).
     *
     * "ok" | "unsupported_sdk" | "no_flash_camera" | "error:<ExceptionName>"
     */
    private fun setTorch(enabled: Boolean): String {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return "unsupported_sdk"
        return try {
            val cameraManager = getSystemService(Context.CAMERA_SERVICE) as CameraManager
            val cameraId = torchCameraId
                ?: pickTorchCameraId(cameraManager.torchCameras())
                    ?.also { torchCameraId = it }
                ?: return "no_flash_camera"
            // Register callback & record latency only once the torch is
            // actually turned ON (or already active), so defensive off() on
            // non-Flash sessions never records a bogus ~0 ms sample.
            if (enabled || torchCallback != null) {
                ensureTorchCallback(cameraManager)
                synchronized(torchTelLock) {
                    torchCallCount++
                    pendingTorchWanted = enabled
                    pendingTorchSentNs = System.nanoTime()
                }
            }
            cameraManager.setTorchMode(cameraId, enabled)
            "ok"
        } catch (e: Exception) {
            synchronized(torchTelLock) {
                pendingTorchSentNs = 0L
            }
            torchCameraId = null
            Log.w("Crowd", "Torch control failed: ${e.message}")
            "error:${e.javaClass.simpleName}"
        }
    }

    /** Torch strength levels (issue-119): >1 = dimmable (Android 13+). Cached. */
    private var torchMaxLevel: Int? = null

    private fun torchLevelSteps(): Int {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return 0
        torchMaxLevel?.let { return it }
        return try {
            val cameraManager = getSystemService(Context.CAMERA_SERVICE) as CameraManager
            val cameraId = torchCameraId
                ?: pickTorchCameraId(cameraManager.torchCameras())
                    ?.also { torchCameraId = it }
                ?: return 0
            val max = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                cameraManager.getCameraCharacteristics(cameraId)
                    .get(CameraCharacteristics.FLASH_INFO_STRENGTH_MAXIMUM_LEVEL) ?: 1
            } else {
                1
            }
            max.also { torchMaxLevel = it }
        } catch (_: Throwable) {
            1
        }
    }

    /**
     * Torch at [level] 0–1 (issue-119). 0 = off; a torch that cannot be dimmed
     * is simply switched on. Same status strings as [setTorch].
     */
    private fun setTorchLevel(level: Double): String {
        if (level <= 0.0) return setTorch(false)
        val max = torchLevelSteps()
        if (max <= 1 || Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            return setTorch(true)
        }
        return try {
            val cameraManager = getSystemService(Context.CAMERA_SERVICE) as CameraManager
            val cameraId = torchCameraId ?: return setTorch(true)
            ensureTorchCallback(cameraManager)
            synchronized(torchTelLock) {
                torchCallCount++
                pendingTorchWanted = true
                pendingTorchSentNs = System.nanoTime()
            }
            val l = Math.round(level * max).toInt().coerceIn(1, max)
            cameraManager.turnOnTorchWithStrengthLevel(cameraId, l)
            "ok"
        } catch (e: Exception) {
            synchronized(torchTelLock) {
                pendingTorchSentNs = 0L
            }
            torchCameraId = null
            Log.w("Crowd", "Torch level failed: ${e.message}")
            "error:${e.javaClass.simpleName}"
        }
    }

    private fun hasTorch(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return false
        return try {
            val cameraManager = getSystemService(Context.CAMERA_SERVICE) as CameraManager
            (torchCameraId ?: pickTorchCameraId(cameraManager.torchCameras())) != null
        } catch (_: Throwable) {
            false
        }
    }

    /** Describe every camera on this device for [pickTorchCameraId]. */
    private fun CameraManager.torchCameras(): List<TorchCamera> =
        cameraIdList.map { id ->
            val chars = getCameraCharacteristics(id)
            TorchCamera(
                id = id,
                hasFlash = chars.get(CameraCharacteristics.FLASH_INFO_AVAILABLE) == true,
                isBack = chars.get(CameraCharacteristics.LENS_FACING) ==
                    CameraCharacteristics.LENS_FACING_BACK,
            )
        }

    private fun acquireMulticastLock(wifiLocks: Boolean): Map<String, Boolean> {
        val wifiManager = try {
            applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
        } catch (t: Throwable) {
            Log.w("Crowd", "getWifiService failed: ${t.javaClass.simpleName} ${t.message}")
            null
        }
        if (wifiManager != null) {
            try {
                if (multicastLock == null) {
                    multicastLock = wifiManager.createMulticastLock("CrowdMulticastLock")
                        .apply { setReferenceCounted(false) }
                }
                multicastLock?.acquire()
            } catch (e: Throwable) {
                Log.w("Crowd", "MulticastLock failed: ${e.javaClass.simpleName} ${e.message}")
            }
        }
        wifiLocksWanted = wifiLocks
        setWifiLocks(wifiLocks && resumed)
        return lockState()
    }

    /**
     * A MulticastLock only lets the radio RECEIVE broadcast/multicast frames; it
     * does not stop Wi-Fi power-save, where the AP buffers frames until the DTIM
     * beacon (~100-300+ ms) and group sync lags. Two Wi-Fi locks keep the radio
     * awake: LOW_LATENCY (API 29+) only takes effect while the app is in the
     * foreground with the screen on, so HIGH_PERF is held too as the fallback.
     * Each is acquired on its own — one failing never blocks the other.
     * Gated by the remote flag `net_wifi_locks_enabled` (Dart side), and held
     * only while the activity is resumed: HIGH_PERF would otherwise keep the
     * radio out of power-save in the background with nothing to receive.
     */
    private fun setWifiLocks(enabled: Boolean) {
        if (!enabled) {
            releaseWifiLocks()
            return
        }
        val wifiManager = try {
            applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
        } catch (t: Throwable) {
            Log.w("Crowd", "getWifiService failed: ${t.javaClass.simpleName} ${t.message}")
            null
        } ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            lowLatencyLock = holdWifiLock(wifiManager, lowLatencyLock,
                WifiManager.WIFI_MODE_FULL_LOW_LATENCY, "CrowdWifiLockLowLatency")
        }
        @Suppress("DEPRECATION")
        highPerfLock = holdWifiLock(wifiManager, highPerfLock,
            WifiManager.WIFI_MODE_FULL_HIGH_PERF, "CrowdWifiLockHighPerf")
    }

    private fun holdWifiLock(
        wifiManager: WifiManager,
        existing: WifiManager.WifiLock?,
        mode: Int,
        tag: String,
    ): WifiManager.WifiLock? = try {
        val lock = existing ?: wifiManager.createWifiLock(mode, tag)
            .apply { setReferenceCounted(false) }
        if (!lock.isHeld) lock.acquire()
        lock
    } catch (e: Throwable) {
        Log.w("Crowd", "$tag failed: ${e.javaClass.simpleName} ${e.message}")
        existing
    }

    private fun releaseWifiLocks() {
        for (lock in listOf(lowLatencyLock, highPerfLock)) {
            try { lock?.let { if (it.isHeld) it.release() } } catch (e: Throwable) {
                Log.w("Crowd", "WifiLock release failed: ${e.javaClass.simpleName}")
            }
        }
    }

    private fun lockState(): Map<String, Boolean> = mapOf(
        "multicast" to (try { multicastLock?.isHeld == true } catch (_: Throwable) { false }),
        "lowLatency" to (try { lowLatencyLock?.isHeld == true } catch (_: Throwable) { false }),
        "highPerf" to (try { highPerfLock?.isHeld == true } catch (_: Throwable) { false }),
    ).also { Log.i("Crowd", "Group network locks: $it") }

    private fun releaseMulticastLock() {
        wifiLocksWanted = false
        try { multicastLock?.let { if (it.isHeld) it.release() } } catch (e: Throwable) {
            Log.w("Crowd", "MulticastLock release failed: ${e.javaClass.simpleName}")
        }
        releaseWifiLocks()
        lockState()
    }
    
    override fun onResume() {
        super.onResume()
        deviceStatePlugin?.setForeground(true)
        ensureWifiLockHandler().post {
            resumed = true
            val held = try { multicastLock?.isHeld == true } catch (_: Throwable) { false }
            if (wifiLocksWanted && held) {
                setWifiLocks(true)
                lockState()
            }
        }
    }

    override fun onPause() {
        super.onPause()
        deviceStatePlugin?.setForeground(false)
        ensureWifiLockHandler().post {
            resumed = false
            releaseWifiLocks()
        }
    }

    override fun onStart() {
        super.onStart()
        deviceStatePlugin?.onActivityStart()
    }

    override fun onStop() {
        deviceStatePlugin?.onActivityStop()
        super.onStop()
    }

    override fun onDestroy() {
        deviceStatePlugin?.onActivityStop()
        clickPlayer?.stop()
        clickPlayer = null
        torchCallback?.let { cb ->
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                try {
                    val cm = getSystemService(Context.CAMERA_SERVICE) as CameraManager
                    cm.unregisterTorchCallback(cb)
                } catch (_: Throwable) {}
            }
        }
        torchCallback = null
        // The engine may outlive this activity without Dart's dispose running;
        // do not leave the locks to the finalizer.
        val h = wifiLockHandler
        val t = wifiLockThread
        wifiLockHandler = null
        wifiLockThread = null
        if (h != null && t != null) {
            h.post {
                releaseMulticastLock()
                t.quitSafely()
            }
        } else {
            releaseMulticastLock()
        }
        super.onDestroy()
    }
}
