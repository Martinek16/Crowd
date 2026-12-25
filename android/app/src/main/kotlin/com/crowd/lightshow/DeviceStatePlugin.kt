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
import android.view.WindowInsets
import android.view.WindowInsetsController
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

    // A show mutes ring + notifications. The previous volumes live in
    // SharedPreferences, so a killed app can still give them back (issue-179).
    private var showMuted = false

    // Saved DND state for visualizer (mirrored to SharedPreferences for crash/force-close recovery)
    private var savedInterruptionFilter: Int = -1

    companion object {
        private const val DND_PREFS = "crowd_stage_dnd"
        private const val KEY_DND_ACTIVE = "dnd_active"
        private const val KEY_SAVED_FILTER = "saved_interruption_filter"
        private const val KEY_SAVED_RING = "saved_ring_volume"
        private const val KEY_SAVED_NOTIFICATION = "saved_notification_volume"
    }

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
        // Safety recovery: restore DND if a previous process crashed or was force-closed mid-show.
        restoreDndIfPending()
        restoreVolumes()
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
            "isInCall" -> {
                // Connected calls only (ringing is MODE_RINGTONE). No permission needed.
                val am = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
                result.success(
                    am.mode == AudioManager.MODE_IN_CALL ||
                        am.mode == AudioManager.MODE_IN_COMMUNICATION
                )
            }
            "startListening" -> {
                startAllListeners()
                result.success(null)
            }
            "stopListening" -> {
                stopAllListeners()
                result.success(null)
            }
            "muteForVisualizer" -> {
                val enableDnd = call.argument<Boolean>("enableDnd") ?: true
                muteForVisualizer(enableDnd)
                result.success(null)
            }
            "unmuteForVisualizer" -> {
                unmuteForVisualizer()
                result.success(null)
            }
            "setStageModeActive" -> {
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
            "setShowBarsHidden" -> {
                result.success(setShowBarsHidden(call.argument<Boolean>("hidden") == true))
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

    /**
     * Hide / show the status and navigation bars through WindowInsetsController
     * (issue-105). An app targeting API 36 runs edge-to-edge on Android 16 and
     * the system ignores Flutter's SystemUiMode.immersiveSticky there, so the
     * show had both bars drawn over it. Only on API 36+ devices: below that the
     * Flutter mode still works and is left alone. Returns true when applied.
     */
    private fun setShowBarsHidden(hidden: Boolean): Boolean {
        if (Build.VERSION.SDK_INT < 36) return false
        val controller = activity?.window?.insetsController ?: return false
        return try {
            if (hidden) {
                controller.systemBarsBehavior =
                    WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
                controller.hide(WindowInsets.Type.systemBars())
            } else {
                controller.show(WindowInsets.Type.systemBars())
            }
            true
        } catch (_: Throwable) {
            false
        }
    }

    private fun muteVolumes() {
        // Wrapped: devices already in DND without ACCESS_NOTIFICATION_POLICY
        // throw SecurityException on setStreamVolume.
        try {
            val am = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
            val prefs = context.getSharedPreferences(DND_PREFS, Context.MODE_PRIVATE)
            val edit = prefs.edit()
            // Never overwrite a pending value: the current one may be our own 0.
            if (!prefs.contains(KEY_SAVED_NOTIFICATION)) {
                edit.putInt(KEY_SAVED_NOTIFICATION, am.getStreamVolume(AudioManager.STREAM_NOTIFICATION))
            }
            if (!prefs.contains(KEY_SAVED_RING)) {
                edit.putInt(KEY_SAVED_RING, am.getStreamVolume(AudioManager.STREAM_RING))
            }
            edit.commit()
            am.setStreamVolume(AudioManager.STREAM_NOTIFICATION, 0, 0)
            am.setStreamVolume(AudioManager.STREAM_RING, 0, 0)
        } catch (_: SecurityException) {
        } catch (_: Throwable) {
        }
    }

    /** Gives the volumes back. A volume the user has raised since is left alone. */
    fun restoreVolumes() {
        if (!::context.isInitialized) return
        try {
            val am = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
            val prefs = context.getSharedPreferences(DND_PREFS, Context.MODE_PRIVATE)
            // Ring first: on many phones notifications follow it.
            for ((key, stream) in listOf(
                KEY_SAVED_RING to AudioManager.STREAM_RING,
                KEY_SAVED_NOTIFICATION to AudioManager.STREAM_NOTIFICATION,
            )) {
                if (!prefs.contains(key)) continue
                if (am.getStreamVolume(stream) == 0) {
                    am.setStreamVolume(stream, prefs.getInt(key, 0), 0)
                }
                prefs.edit().remove(key).commit()
            }
        } catch (_: SecurityException) {
        } catch (_: Throwable) {
        }
    }

    /** The app left the screen; the process may be killed from here on. */
    fun onActivityStop() {
        restoreDndIfPending()
        // A call screen also stops the activity: don't start ringing mid-show.
        val am = context.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
        if (am?.mode != AudioManager.MODE_RINGTONE) restoreVolumes()
    }

    fun onActivityStart() {
        if (showMuted) muteVolumes()
    }

    private fun muteForVisualizer(enableDnd: Boolean) {
        // 1. Mute audio streams
        showMuted = true
        muteVolumes()

        if (!enableDnd) return

        // 2. Enable DND (blocks all notifications + LEDs/dots) only when the user
        //    enabled the setting and ACCESS_NOTIFICATION_POLICY is granted.
        //    Persist the previous filter synchronously BEFORE switching so a
        //    crash or force-close can always restore it on the next launch.
        try {
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            val prefs = context.getSharedPreferences(DND_PREFS, Context.MODE_PRIVATE)
            val alreadyActive = savedInterruptionFilter != -1 || prefs.getBoolean(KEY_DND_ACTIVE, false)
            if (nm.isNotificationPolicyAccessGranted && !alreadyActive) {
                val previous = nm.currentInterruptionFilter
                savedInterruptionFilter = previous
                prefs.edit()
                    .putBoolean(KEY_DND_ACTIVE, true)
                    .putInt(KEY_SAVED_FILTER, previous)
                    .commit()
                nm.setInterruptionFilter(NotificationManager.INTERRUPTION_FILTER_NONE)
            }
        } catch (_: SecurityException) {
        } catch (_: Throwable) {
        }
    }

    private fun unmuteForVisualizer() {
        showMuted = false
        // DND first: under "total silence" a volume cannot be set.
        restoreDndIfPending()
        restoreVolumes()
    }

    /**
     * Safety restore for Do Not Disturb: restores the persisted pre-show
     * interruption filter if Stage Mode exited normally, backgrounded (onStop),
     * destroyed (onDestroy), or previously crashed / was force-closed.
     */
    fun restoreDndIfPending() {
        if (!::context.isInitialized) return
        val prefs = context.getSharedPreferences(DND_PREFS, Context.MODE_PRIVATE)
        val pendingInPrefs = prefs.getBoolean(KEY_DND_ACTIVE, false)
        val filterToRestore = when {
            savedInterruptionFilter != -1 -> savedInterruptionFilter
            pendingInPrefs -> prefs.getInt(
                KEY_SAVED_FILTER,
                NotificationManager.INTERRUPTION_FILTER_ALL,
            )
            else -> return
        }
        try {
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (nm.isNotificationPolicyAccessGranted) {
                nm.setInterruptionFilter(filterToRestore)
            }
        } catch (_: SecurityException) {
        } catch (_: Throwable) {
        } finally {
            savedInterruptionFilter = -1
            prefs.edit()
                .remove(KEY_DND_ACTIVE)
                .remove(KEY_SAVED_FILTER)
                .commit()
        }
    }

    // --- State building ---
    private fun buildStateMap(): Map<String, Any?> {
        val batteryInfo = getBatteryInfo()
        return mapOf(
            "batteryLevel" to batteryInfo["level"],
            "isCharging" to batteryInfo["isCharging"],
            "batteryStatus" to batteryInfo["status"],
            "pluggedType" to batteryInfo["pluggedType"],
            "batteryCurrentMa" to batteryInfo["currentMa"],
            "batteryTempC" to batteryInfo["tempC"],
            "batteryVoltageMv" to batteryInfo["voltageMv"],
            "batteryChargeMah" to batteryInfo["chargeCounterMah"],
            "batteryCapacityMah" to batteryInfo["capacityMah"],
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

    private fun getBatteryInfo(): Map<String, Any?> {
        var level = 1.0
        var isCharging = false
        var statusStr = "unknown"
        var pluggedType = "none"
        var tempC: Double? = null
        var voltageMv: Int? = null
        var currentMa: Double? = null
        var chargeCounterMah: Double? = null
        var capacityMah: Double? = null

        try {
            val bm = context.getSystemService(Context.BATTERY_SERVICE) as BatteryManager
            val cap = bm.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY)
            if (cap in 0..100) {
                level = (cap / 100.0).coerceIn(0.0, 1.0)
            }

            // Current in microamperes -> convert to mA (signed: negative=discharge, positive=charge)
            val curNow = bm.getIntProperty(BatteryManager.BATTERY_PROPERTY_CURRENT_NOW)
            if (curNow != Int.MIN_VALUE && curNow != 0) {
                currentMa = curNow / 1000.0
            }

            // Charge counter in microampere-hours -> convert to mAh
            val chargeCounter = bm.getIntProperty(BatteryManager.BATTERY_PROPERTY_CHARGE_COUNTER)
            if (chargeCounter > 0 && chargeCounter != Int.MIN_VALUE) {
                chargeCounterMah = chargeCounter / 1000.0
                if (level > 0.05) {
                    capacityMah = chargeCounterMah / level
                }
            }

            // Fallback for factory design capacity via PowerProfile reflection
            if (capacityMah == null) {
                try {
                    val powerProfileClass = Class.forName("com.android.internal.os.PowerProfile")
                    val powerProfile = powerProfileClass.getConstructor(Context::class.java).newInstance(context)
                    val capProfile = powerProfileClass.getMethod("getBatteryCapacity").invoke(powerProfile) as? Double
                    if (capProfile != null && capProfile > 0) {
                        capacityMah = capProfile
                    }
                } catch (_: Throwable) {}
            }

            // Sticky intent for ACTION_BATTERY_CHANGED (instant, no broadcast receiver required)
            val filter = IntentFilter(Intent.ACTION_BATTERY_CHANGED)
            val batteryStatus = context.registerReceiver(null, filter)
            if (batteryStatus != null) {
                val status = batteryStatus.getIntExtra(BatteryManager.EXTRA_STATUS, -1)
                isCharging = status == BatteryManager.BATTERY_STATUS_CHARGING ||
                             status == BatteryManager.BATTERY_STATUS_FULL
                statusStr = when (status) {
                    BatteryManager.BATTERY_STATUS_CHARGING -> "charging"
                    BatteryManager.BATTERY_STATUS_DISCHARGING -> "discharging"
                    BatteryManager.BATTERY_STATUS_FULL -> "full"
                    BatteryManager.BATTERY_STATUS_NOT_CHARGING -> "not_charging"
                    else -> "unknown"
                }

                val plugged = batteryStatus.getIntExtra(BatteryManager.EXTRA_PLUGGED, -1)
                pluggedType = when (plugged) {
                    BatteryManager.BATTERY_PLUGGED_AC -> "ac"
                    BatteryManager.BATTERY_PLUGGED_USB -> "usb"
                    BatteryManager.BATTERY_PLUGGED_WIRELESS -> "wireless"
                    0 -> "none"
                    else -> "unknown"
                }

                val temp = batteryStatus.getIntExtra(BatteryManager.EXTRA_TEMPERATURE, -1)
                if (temp > 0) {
                    tempC = temp / 10.0 // tenths of a degree Celsius
                }

                val volt = batteryStatus.getIntExtra(BatteryManager.EXTRA_VOLTAGE, -1)
                if (volt > 0) {
                    voltageMv = volt
                }
            }
        } catch (_: Exception) {}

        return mapOf(
            "level" to level,
            "isCharging" to isCharging,
            "status" to statusStr,
            "pluggedType" to pluggedType,
            "currentMa" to currentMa,
            "tempC" to tempC,
            "voltageMv" to voltageMv,
            "chargeCounterMah" to chargeCounterMah,
            "capacityMah" to capacityMah
        )
    }

    private fun getBatteryLevel(): Double {
        return (getBatteryInfo()["level"] as? Double) ?: 1.0
    }

    private fun isPowerSaveMode(): Boolean {
        val pm = context.getSystemService(Context.POWER_SERVICE) as PowerManager
        return pm.isPowerSaveMode
    }

    private fun getThermalState(): String {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val pm = context.getSystemService(Context.POWER_SERVICE) as PowerManager
            // Predictive thermal headroom (Android 11+ / API 30+): lets Crowd calm
            // flash / FPS slightly BEFORE the OS forcibly dims the display.
            var headroomTier = 0 // 0=nominal, 1=fair, 2=serious, 3=critical
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                try {
                    val headroom = pm.getThermalHeadroom(10)
                    if (!headroom.isNaN()) {
                        headroomTier = when {
                            headroom >= 0.95f -> 3
                            headroom >= 0.85f -> 2
                            headroom >= 0.70f -> 1
                            else -> 0
                        }
                    }
                } catch (_: Throwable) {}
            }
            val statusTier = when (pm.currentThermalStatus) {
                PowerManager.THERMAL_STATUS_NONE -> 0
                PowerManager.THERMAL_STATUS_LIGHT,
                PowerManager.THERMAL_STATUS_MODERATE -> 1
                PowerManager.THERMAL_STATUS_SEVERE -> 2
                PowerManager.THERMAL_STATUS_CRITICAL,
                PowerManager.THERMAL_STATUS_EMERGENCY,
                PowerManager.THERMAL_STATUS_SHUTDOWN -> 3
                else -> 0
            }
            return when (maxOf(statusTier, headroomTier)) {
                3 -> "critical"
                2 -> "serious"
                1 -> "fair"
                else -> "nominal"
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
