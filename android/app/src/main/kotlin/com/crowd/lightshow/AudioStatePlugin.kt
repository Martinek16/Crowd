package com.crowd.lightshow

import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothProfile
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.media.AudioDeviceCallback
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.media.AudioRecordingConfiguration
import android.os.Build
import android.os.PowerManager
import android.os.Handler
import android.os.Looper
import androidx.core.content.ContextCompat
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class AudioStatePlugin : FlutterPlugin, MethodChannel.MethodCallHandler,
    EventChannel.StreamHandler {

    private lateinit var context: Context
    private lateinit var methodChannel: MethodChannel
    private lateinit var eventChannel: EventChannel

    private var eventSink: EventChannel.EventSink? = null
    private val mainHandler = Handler(Looper.getMainLooper())

    private var audioDeviceCallback: AudioDeviceCallback? = null
    private var scoReceiver: BroadcastReceiver? = null
    private var lastRouteChangeMs: Long = 0

    // Debounce
    private var pendingUpdate: Runnable? = null
    private val debounceMs = 100L

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        methodChannel = MethodChannel(binding.binaryMessenger, "crowd/audio_state")
        eventChannel = EventChannel(binding.binaryMessenger, "crowd/audio_state_events")
        methodChannel.setMethodCallHandler(this)
        eventChannel.setStreamHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        stopAllListeners()
        methodChannel.setMethodCallHandler(null)
        eventChannel.setStreamHandler(null)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getAudioState" -> result.success(buildStateMap())
            "getMicDiagnostics" -> result.success(buildDiagnosticsMap())
            "startListening" -> {
                startAllListeners()
                result.success(null)
            }
            "stopListening" -> {
                stopAllListeners()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
        startAllListeners()
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
        stopAllListeners()
    }

    private fun buildStateMap(): Map<String, Any?> {
        val am = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        val outputs = am.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
        val inputs = am.getDevices(AudioManager.GET_DEVICES_INPUTS)

        val route = classifyRoute(outputs)
        val hasBluetooth = outputs.any { isBluetoothDevice(it) }
        val hasWired = outputs.any { isWiredDevice(it) }
        val hasMic = inputs.isNotEmpty()

        val permission = getRecordPermission()

        return mapOf(
            "route" to route,
            "isBluetooth" to hasBluetooth,
            "isWired" to hasWired,
            "hasMicrophone" to hasMic,
            "permission" to permission,
            "lastRouteChange" to if (lastRouteChangeMs > 0) lastRouteChangeMs else null,
        )
    }

    private fun classifyRoute(outputs: Array<AudioDeviceInfo>): String {
        // Priority: bluetooth > wired > speaker
        for (dev in outputs) {
            if (isBluetoothDevice(dev)) {
                return when (dev.type) {
                    AudioDeviceInfo.TYPE_BLUETOOTH_A2DP -> "bluetoothA2DP"
                    AudioDeviceInfo.TYPE_BLUETOOTH_SCO -> "bluetoothSCO"
                    else -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                            dev.type == AudioDeviceInfo.TYPE_BLE_HEADSET) {
                            "bluetoothLE"
                        } else "bluetoothA2DP"
                    }
                }
            }
        }
        for (dev in outputs) {
            if (isWiredDevice(dev)) {
                return if (dev.type == AudioDeviceInfo.TYPE_WIRED_HEADSET) "wiredHeadset"
                else "wiredHeadphones"
            }
        }
        return "builtInSpeaker"
    }

    private fun isBluetoothDevice(dev: AudioDeviceInfo): Boolean {
        return dev.type == AudioDeviceInfo.TYPE_BLUETOOTH_A2DP ||
                dev.type == AudioDeviceInfo.TYPE_BLUETOOTH_SCO ||
                (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                        dev.type == AudioDeviceInfo.TYPE_BLE_HEADSET)
    }

    private fun isWiredDevice(dev: AudioDeviceInfo): Boolean {
        return dev.type == AudioDeviceInfo.TYPE_WIRED_HEADSET ||
                dev.type == AudioDeviceInfo.TYPE_WIRED_HEADPHONES ||
                dev.type == AudioDeviceInfo.TYPE_USB_HEADSET
    }

    private fun buildDiagnosticsMap(): Map<String, Any?> {
        val am = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager

        val permission = getRecordPermission()

        // Audio mode — IN_CALL / IN_COMMUNICATION means another component holds the mic
        val mode = when (am.mode) {
            AudioManager.MODE_IN_CALL -> "inCall"
            AudioManager.MODE_IN_COMMUNICATION -> "inCommunication"
            AudioManager.MODE_RINGTONE -> "ringtone"
            AudioManager.MODE_NORMAL -> "normal"
            else -> "unknown"
        }

        val ringer = when (am.ringerMode) {
            AudioManager.RINGER_MODE_SILENT -> "silent"
            AudioManager.RINGER_MODE_VIBRATE -> "vibrate"
            AudioManager.RINGER_MODE_NORMAL -> "normal"
            else -> "unknown"
        }

        val micMuted = try { am.isMicrophoneMute } catch (_: Exception) { false }

        // Active recording clients (other apps recording audio) — API 24+
        val activeRecorders: Int = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            try { am.activeRecordingConfigurations.size } catch (_: Exception) { -1 }
        } else -1

        val powerSave: Boolean = try {
            val pm = context.getSystemService(Context.POWER_SERVICE) as PowerManager
            pm.isPowerSaveMode
        } catch (_: Exception) { false }

        return mapOf(
            "permission" to permission,
            "audioMode" to mode,
            "ringerMode" to ringer,
            "micMuted" to micMuted,
            "activeRecorders" to activeRecorders,
            "powerSaveMode" to powerSave,
        )
    }

    private fun getRecordPermission(): String {
        return if (ContextCompat.checkSelfPermission(
                context, android.Manifest.permission.RECORD_AUDIO
            ) == PackageManager.PERMISSION_GRANTED
        ) "granted" else "denied"
    }

    // --- Listeners ---
    private fun startAllListeners() {
        startAudioDeviceCallback()
        startScoReceiver()
    }

    private fun stopAllListeners() {
        stopAudioDeviceCallback()
        stopScoReceiver()
        pendingUpdate?.let { mainHandler.removeCallbacks(it) }
    }

    private fun startAudioDeviceCallback() {
        if (audioDeviceCallback != null) return
        val am = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        audioDeviceCallback = object : AudioDeviceCallback() {
            override fun onAudioDevicesAdded(addedDevices: Array<out AudioDeviceInfo>?) {
                lastRouteChangeMs = System.currentTimeMillis()
                scheduleUpdate()
            }
            override fun onAudioDevicesRemoved(removedDevices: Array<out AudioDeviceInfo>?) {
                lastRouteChangeMs = System.currentTimeMillis()
                scheduleUpdate()
            }
        }
        am.registerAudioDeviceCallback(audioDeviceCallback, mainHandler)
    }

    private fun stopAudioDeviceCallback() {
        audioDeviceCallback?.let {
            val am = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
            am.unregisterAudioDeviceCallback(it)
        }
        audioDeviceCallback = null
    }

    private fun startScoReceiver() {
        if (scoReceiver != null) return
        scoReceiver = object : BroadcastReceiver() {
            override fun onReceive(ctx: Context?, intent: Intent?) {
                when (intent?.action) {
                    AudioManager.ACTION_SCO_AUDIO_STATE_UPDATED -> {
                        lastRouteChangeMs = System.currentTimeMillis()
                        scheduleUpdate()
                    }
                    AudioManager.ACTION_AUDIO_BECOMING_NOISY -> {
                        // Headphones unplugged etc.
                        lastRouteChangeMs = System.currentTimeMillis()
                        scheduleUpdate()
                    }
                }
            }
        }
        val filter = IntentFilter().apply {
            addAction(AudioManager.ACTION_SCO_AUDIO_STATE_UPDATED)
            addAction(AudioManager.ACTION_AUDIO_BECOMING_NOISY)
        }
        context.registerReceiver(scoReceiver, filter)
    }

    private fun stopScoReceiver() {
        scoReceiver?.let {
            try { context.unregisterReceiver(it) } catch (_: Exception) {}
        }
        scoReceiver = null
    }

    private fun scheduleUpdate() {
        pendingUpdate?.let { mainHandler.removeCallbacks(it) }
        val runnable = Runnable { emitState() }
        pendingUpdate = runnable
        mainHandler.postDelayed(runnable, debounceMs)
    }

    private fun emitState() {
        val state = buildStateMap()
        mainHandler.post { eventSink?.success(state) }
    }
}
