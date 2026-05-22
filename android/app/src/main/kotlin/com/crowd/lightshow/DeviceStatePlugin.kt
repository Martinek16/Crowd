package com.crowd.lightshow

import android.app.Activity
import android.app.NotificationManager
import android.net.Uri
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.media.AudioManager
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.os.BatteryManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.provider.Settings
import android.view.WindowManager
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class DeviceStatePlugin : FlutterPlugin, MethodChannel.MethodCallHandler,
    EventChannel.StreamHandler, ActivityAware {

    private lateinit var context: Context
    private lateinit var methodChannel: MethodChannel
    private lateinit var eventChannel: EventChannel
    private var activity: Activity? = null

    private var eventSink: EventChannel.EventSink? = null
    private val mainHandler = Handler(Looper.getMainLooper())

    // Receivers & callbacks
    private var screenReceiver: BroadcastReceiver? = null
    private var powerSaverReceiver: BroadcastReceiver? = null
    private var networkCallback: ConnectivityManager.NetworkCallback? = null
    private var thermalListener: Any? = null // PowerManager.OnThermalStatusChangedListener (API 29+)

    // Cached state (avoids redundant events via debouncing)
    private var cachedState: Map<String, Any?> = emptyMap()
    private var pendingUpdate: Runnable? = null
    private val debounceMs = 100L

    // Saved volumes for visualizer mute/unmute
    private var savedNotificationVolume: Int = -1
    private var savedRingVolume: Int = -1

    // Saved DND state for visualizer
    private var savedInterruptionFilter: Int = -1

    // Current known state
    private var isForeground = true
    private var isScreenOn = true
    private var networkType = "unknown"

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        methodChannel = MethodChannel(binding.binaryMessenger, "crowd/device_state")
        eventChannel = EventChannel(binding.binaryMessenger, "crowd/device_state_events")
        methodChannel.setMethodCallHandler(this)
        eventChannel.setStreamHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        stopAllListeners()
        methodChannel.setMethodCallHandler(null)
        eventChannel.setStreamHandler(null)
    }

    // --- ActivityAware ---
    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activity = binding.activity
    }
    override fun onDetachedFromActivityForConfigChanges() { activity = null }
    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
        activity = binding.activity
    }
    override fun onDetachedFromActivity() { activity = null }

    // --- MethodChannel ---
    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getDeviceState" -> result.success(buildStateMap())
            "startListening" -> {
                startAllListeners()
                result.success(null)
            }
            "stopListening" -> {
                stopAllListeners()
                result.success(null)
            }
            "muteForVisualizer" -> {
                muteForVisualizer()
                result.success(null)
            }
            "unmuteForVisualizer" -> {
                unmuteForVisualizer()
                result.success(null)
            }
            "isBatteryOptimized" -> {
                val pm = context.getSystemService(Context.POWER_SERVICE) as PowerManager
                // Returns true if battery optimization is ACTIVE (i.e. the app is NOT exempted).
                // Only meaningful on API 23+; older devices never apply Doze.
                val optimized = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    !pm.isIgnoringBatteryOptimizations(context.packageName)
                } else {
                    false
                }
                result.success(optimized)
            }
            "requestBatteryExemption" -> {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    val intent = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply {
                        data = Uri.parse("package:${context.packageName}")
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    activity?.startActivity(intent) ?: context.startActivity(intent)
                }
                result.success(null)
            }
            "hasDndPermission" -> {
                val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                result.success(nm.isNotificationPolicyAccessGranted)
            }
            "requestDndAccess" -> {
                val intent = Intent(Settings.ACTION_NOTIFICATION_POLICY_ACCESS_SETTINGS)
                intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                activity?.startActivity(intent) ?: context.startActivity(intent)
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    // --- EventChannel ---
    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
        startAllListeners()
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
        stopAllListeners()
    }

    // --- Visualizer mute + DND ---

    private fun muteForVisualizer() {
        // 1. Mute audio streams
        val am = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        if (savedNotificationVolume == -1) {
            savedNotificationVolume = am.getStreamVolume(AudioManager.STREAM_NOTIFICATION)
        }
        if (savedRingVolume == -1) {
            savedRingVolume = am.getStreamVolume(AudioManager.STREAM_RING)
        }
        am.setStreamVolume(AudioManager.STREAM_NOTIFICATION, 0, 0)
        am.setStreamVolume(AudioManager.STREAM_RING, 0, 0)

        // 2. Enable DND (blocks all notifications + LEDs/dots) if permission is granted.
        //    ACCESS_NOTIFICATION_POLICY is a special permission the user must grant
        //    once in Settings → Apps → Special app access → Do Not Disturb.
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (nm.isNotificationPolicyAccessGranted && savedInterruptionFilter == -1) {
            savedInterruptionFilter = nm.currentInterruptionFilter
            nm.setInterruptionFilter(NotificationManager.INTERRUPTION_FILTER_NONE)
        }
    }

    private fun unmuteForVisualizer() {
        // 1. Restore audio streams
        val am = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        if (savedNotificationVolume >= 0) {
            am.setStreamVolume(AudioManager.STREAM_NOTIFICATION, savedNotificationVolume, 0)
            savedNotificationVolume = -1
        }
        if (savedRingVolume >= 0) {
            am.setStreamVolume(AudioManager.STREAM_RING, savedRingVolume, 0)
            savedRingVolume = -1
        }

        // 2. Restore previous DND/interruption filter
        if (savedInterruptionFilter != -1) {
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (nm.isNotificationPolicyAccessGranted) {
                nm.setInterruptionFilter(savedInterruptionFilter)
            }
            savedInterruptionFilter = -1
        }
    }

    // --- State building ---
    private fun buildStateMap(): Map<String, Any?> {
        return mapOf(
            "batteryLevel" to getBatteryLevel(),
            "lowPowerMode" to isPowerSaveMode(),
            "thermalState" to getThermalState(),
            "brightness" to getBrightness(),
            "refreshRate" to getRefreshRate(),
            "networkType" to networkType,
            "isForeground" to isForeground,
            "isScreenOn" to isScreenOn,
            // Device identity — static hardware info for telemetry
            "model" to Build.MODEL,
            "manufacturer" to Build.MANUFACTURER,
            "osVersion" to Build.VERSION.RELEASE,
            "apiLevel" to Build.VERSION.SDK_INT,
        )
    }

    private fun getBatteryLevel(): Double {
        return try {
            val bm = context.getSystemService(Context.BATTERY_SERVICE) as BatteryManager
            val level = bm.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY)
            (level / 100.0).coerceIn(0.0, 1.0)
        } catch (e: Exception) {
            1.0 // safe default
        }
    }

    private fun isPowerSaveMode(): Boolean {
        val pm = context.getSystemService(Context.POWER_SERVICE) as PowerManager
        return pm.isPowerSaveMode
    }

    private fun getThermalState(): String {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val pm = context.getSystemService(Context.POWER_SERVICE) as PowerManager
            return when (pm.currentThermalStatus) {
                PowerManager.THERMAL_STATUS_NONE -> "nominal"
                PowerManager.THERMAL_STATUS_LIGHT -> "fair"
                PowerManager.THERMAL_STATUS_MODERATE -> "fair"
                PowerManager.THERMAL_STATUS_SEVERE -> "serious"
                PowerManager.THERMAL_STATUS_CRITICAL -> "critical"
                PowerManager.THERMAL_STATUS_EMERGENCY -> "critical"
                PowerManager.THERMAL_STATUS_SHUTDOWN -> "critical"
                else -> "unknown"
            }
        }
        return "nominal" // Pre-API 29 fallback
    }

    private fun getBrightness(): Double {
        return try {
            val raw = Settings.System.getInt(
                context.contentResolver,
                Settings.System.SCREEN_BRIGHTNESS,
                128
            )
            (raw / 255.0).coerceIn(0.0, 1.0)
        } catch (e: Exception) {
            1.0
        }
    }

    private fun getRefreshRate(): Double {
        val wm = context.getSystemService(Context.WINDOW_SERVICE) as WindowManager
        return wm.defaultDisplay.refreshRate.toDouble()
    }

    // --- Listeners ---
    private fun startAllListeners() {
        startScreenReceiver()
        startPowerSaverReceiver()
        startNetworkCallback()
        startThermalListener()
    }

    private fun stopAllListeners() {
        stopScreenReceiver()
        stopPowerSaverReceiver()
        stopNetworkCallback()
        stopThermalListener()
        pendingUpdate?.let { mainHandler.removeCallbacks(it) }
    }

    private fun startScreenReceiver() {
        if (screenReceiver != null) return
        screenReceiver = object : BroadcastReceiver() {
            override fun onReceive(ctx: Context?, intent: Intent?) {
                when (intent?.action) {
                    Intent.ACTION_SCREEN_ON -> {
                        isScreenOn = true
                        scheduleUpdate()
                    }
                    Intent.ACTION_SCREEN_OFF -> {
                        isScreenOn = false
                        scheduleUpdate()
                    }
                    Intent.ACTION_USER_PRESENT -> {
                        // Screen unlocked, consider foreground
                        isForeground = true
                        scheduleUpdate()
                    }
                }
            }
        }
        val filter = IntentFilter().apply {
            addAction(Intent.ACTION_SCREEN_ON)
            addAction(Intent.ACTION_SCREEN_OFF)
            addAction(Intent.ACTION_USER_PRESENT)
        }
        context.registerReceiver(screenReceiver, filter)
    }

    private fun stopScreenReceiver() {
        screenReceiver?.let {
            try { context.unregisterReceiver(it) } catch (_: Exception) {}
        }
        screenReceiver = null
    }

    private fun startPowerSaverReceiver() {
        if (powerSaverReceiver != null) return
        powerSaverReceiver = object : BroadcastReceiver() {
            override fun onReceive(ctx: Context?, intent: Intent?) {
                scheduleUpdate()
            }
        }
        val filter = IntentFilter(PowerManager.ACTION_POWER_SAVE_MODE_CHANGED)
        context.registerReceiver(powerSaverReceiver, filter)
    }

    private fun stopPowerSaverReceiver() {
        powerSaverReceiver?.let {
            try { context.unregisterReceiver(it) } catch (_: Exception) {}
        }
        powerSaverReceiver = null
    }

    private fun startNetworkCallback() {
        if (networkCallback != null) return
        val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        networkCallback = object : ConnectivityManager.NetworkCallback() {
            override fun onCapabilitiesChanged(network: Network, caps: NetworkCapabilities) {
                networkType = when {
                    caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> "wifi"
                    caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> "cellular"
                    caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) -> "wifi"
                    else -> "unknown"
                }
                scheduleUpdate()
            }
            override fun onLost(network: Network) {
                networkType = "none"
                scheduleUpdate()
            }
        }
        val request = NetworkRequest.Builder()
            .addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            .build()
        cm.registerNetworkCallback(request, networkCallback!!)
    }

    private fun stopNetworkCallback() {
        networkCallback?.let {
            val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
            try { cm.unregisterNetworkCallback(it) } catch (_: Exception) {}
        }
        networkCallback = null
    }

    @Suppress("NewApi")
    private fun startThermalListener() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && thermalListener == null) {
            val pm = context.getSystemService(Context.POWER_SERVICE) as PowerManager
            val listener = PowerManager.OnThermalStatusChangedListener { _ ->
                scheduleUpdate()
            }
            pm.addThermalStatusListener(mainHandler::post, listener)
            thermalListener = listener
        }
    }

    @Suppress("NewApi")
    private fun stopThermalListener() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && thermalListener != null) {
            val pm = context.getSystemService(Context.POWER_SERVICE) as PowerManager
            pm.removeThermalStatusListener(
                thermalListener as PowerManager.OnThermalStatusChangedListener
            )
            thermalListener = null
        }
    }

    // --- Debounced event emission ---
    private fun scheduleUpdate() {
        pendingUpdate?.let { mainHandler.removeCallbacks(it) }
        val runnable = Runnable { emitState() }
        pendingUpdate = runnable
        mainHandler.postDelayed(runnable, debounceMs)
    }

    private fun emitState() {
        val state = buildStateMap()
        if (state != cachedState) {
            cachedState = state
            mainHandler.post { eventSink?.success(state) }
        }
    }

    /// Called from Activity lifecycle to track foreground state
    fun setForeground(fg: Boolean) {
        isForeground = fg
        scheduleUpdate()
    }
}
