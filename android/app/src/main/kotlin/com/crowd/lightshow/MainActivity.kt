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
    private var wifiLock: WifiManager.WifiLock? = null

    private var deviceStatePlugin: DeviceStatePlugin? = null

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
                    acquireMulticastLock()
                    result.success(true)
                }
                "releaseMulticastLock" -> {
                    releaseMulticastLock()
                    result.success(true)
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

    private fun acquireMulticastLock() {
        val wifiManager = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
        if (multicastLock == null) {
            multicastLock = wifiManager.createMulticastLock("CrowdMulticastLock")
            multicastLock?.setReferenceCounted(true)
        }
        multicastLock?.acquire()

        // A MulticastLock only lets the radio RECEIVE broadcast/multicast frames;
        // it does not stop Wi-Fi power-save. In power-save the AP buffers
        // broadcast frames and delivers them only at the DTIM beacon (~100-300+ ms),
        // which makes group sync ticks (UDP broadcast) lag by up to half a second.
        // A high-performance / low-latency WifiLock keeps the radio awake so frames
        // arrive promptly. Released together with the multicast lock.
        if (wifiLock == null) {
            val mode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                WifiManager.WIFI_MODE_FULL_LOW_LATENCY
            } else {
                @Suppress("DEPRECATION")
                WifiManager.WIFI_MODE_FULL_HIGH_PERF
            }
            wifiLock = wifiManager.createWifiLock(mode, "CrowdWifiLock")
            wifiLock?.setReferenceCounted(true)
        }
        wifiLock?.acquire()
        Log.d("Crowd", "Group network locks acquired (multicast=${multicastLock?.isHeld}, wifi=${wifiLock?.isHeld})")
    }

    private fun releaseMulticastLock() {
        multicastLock?.let { if (it.isHeld) it.release() }
        wifiLock?.let { if (it.isHeld) it.release() }
        Log.d("Crowd", "Group network locks released (multicast=${multicastLock?.isHeld}, wifi=${wifiLock?.isHeld})")
    }
    
    override fun onResume() {
        super.onResume()
        deviceStatePlugin?.setForeground(true)
    }

    override fun onPause() {
        super.onPause()
        deviceStatePlugin?.setForeground(false)
    }

    override fun onDestroy() {
        super.onDestroy()
    }
}
