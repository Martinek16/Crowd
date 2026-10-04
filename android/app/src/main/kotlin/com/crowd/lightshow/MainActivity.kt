package com.crowd.lightshow

import android.content.Context
import android.content.Intent
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import android.net.wifi.WifiManager
import android.os.Build
import android.provider.Settings
import android.util.Log
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity: FlutterActivity() {
    private val PLATFORM_CHANNEL = "com.crowd.lightshow/platform"
    private var multicastLock: WifiManager.MulticastLock? = null
    private var lowLatencyLock: WifiManager.WifiLock? = null
    private var highPerfLock: WifiManager.WifiLock? = null
    /** What Dart asked for; held only while resumed (see onPause/onResume). */
    private var wifiLocksWanted = false
    private var resumed = false

    private var deviceStatePlugin: DeviceStatePlugin? = null
    private var clickPlayer: BeatClickPlayer? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        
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
                    result.success(acquireMulticastLock(wifiLocks))
                }
                "setWifiLocks" -> {
                    // Only while the multicast lock is held (a group screen is open).
                    if (multicastLock?.isHeld == true) {
                        wifiLocksWanted = call.argument<Boolean>("enabled") ?: false
                        setWifiLocks(wifiLocksWanted && resumed)
                    }
                    result.success(lockState())
                }
                "releaseMulticastLock" -> {
                    releaseMulticastLock()
                    result.success(true)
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
                        @Suppress("DEPRECATION")
                        val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
                        @Suppress("DEPRECATION")
                        wm.isWifiEnabled = true
                        result.success("enabled")
                    }
                }
                "currentSsid" -> {
                    result.success(currentSsid())
                }
                "isWifiEnabled" -> {
                    val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
                    result.success(wm.isWifiEnabled)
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
            val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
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
            cameraManager.setTorchMode(cameraId, enabled)
            "ok"
        } catch (e: Exception) {
            torchCameraId = null
            Log.w("Crowd", "Torch control failed: ${e.message}")
            "error:${e.javaClass.simpleName}"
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
        val wifiManager = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
        try {
            if (multicastLock == null) {
                multicastLock = wifiManager.createMulticastLock("CrowdMulticastLock")
                    .apply { setReferenceCounted(false) }
            }
            multicastLock?.acquire()
        } catch (e: Exception) {
            Log.w("Crowd", "MulticastLock failed: ${e.javaClass.simpleName} ${e.message}")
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
        val wifiManager = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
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
    } catch (e: Exception) {
        Log.w("Crowd", "$tag failed: ${e.javaClass.simpleName} ${e.message}")
        existing
    }

    private fun releaseWifiLocks() {
        for (lock in listOf(lowLatencyLock, highPerfLock)) {
            try { lock?.let { if (it.isHeld) it.release() } } catch (e: Exception) {
                Log.w("Crowd", "WifiLock release failed: ${e.javaClass.simpleName}")
            }
        }
    }

    private fun lockState(): Map<String, Boolean> = mapOf(
        "multicast" to (multicastLock?.isHeld == true),
        "lowLatency" to (lowLatencyLock?.isHeld == true),
        "highPerf" to (highPerfLock?.isHeld == true),
    ).also { Log.i("Crowd", "Group network locks: $it") }

    private fun releaseMulticastLock() {
        wifiLocksWanted = false
        try { multicastLock?.let { if (it.isHeld) it.release() } } catch (e: Exception) {
            Log.w("Crowd", "MulticastLock release failed: ${e.javaClass.simpleName}")
        }
        releaseWifiLocks()
        lockState()
    }
    
    override fun onResume() {
        super.onResume()
        resumed = true
        deviceStatePlugin?.setForeground(true)
        if (wifiLocksWanted && multicastLock?.isHeld == true) {
            setWifiLocks(true)
            lockState()
        }
    }

    override fun onPause() {
        super.onPause()
        resumed = false
        deviceStatePlugin?.setForeground(false)
        releaseWifiLocks()
    }

    override fun onDestroy() {
        clickPlayer?.stop()
        clickPlayer = null
        // The engine may outlive this activity without Dart's dispose running;
        // do not leave the locks to the finalizer.
        releaseMulticastLock()
        super.onDestroy()
    }
}
