package com.crowd.lightshow

import android.content.Context
import android.content.Intent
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
                    val success = setTorch(enabled)
                    result.success(success)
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

    private fun setTorch(enabled: Boolean): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return false
        return try {
            val cameraManager = getSystemService(Context.CAMERA_SERVICE) as CameraManager
            val cameraId = cameraManager.cameraIdList.firstOrNull() ?: return false
            cameraManager.setTorchMode(cameraId, enabled)
            true
        } catch (e: Exception) {
            Log.w("Crowd", "Torch control failed: ${e.message}")
            false
        }
    }

    private fun acquireMulticastLock() {
        if (multicastLock == null) {
            val wifiManager = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
            multicastLock = wifiManager.createMulticastLock("CrowdMulticastLock")
            multicastLock?.setReferenceCounted(true)
        }
        multicastLock?.acquire()
        Log.d("Crowd", "MulticastLock acquired (held=${multicastLock?.isHeld})")
    }

    private fun releaseMulticastLock() {
        multicastLock?.let {
            if (it.isHeld) {
                it.release()
            }
        }
        Log.d("Crowd", "MulticastLock released (held=${multicastLock?.isHeld})")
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
