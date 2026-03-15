package com.crowd.lightshow

import android.Manifest
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothGatt
import android.bluetooth.BluetoothGattCharacteristic
import android.bluetooth.BluetoothGattServer
import android.bluetooth.BluetoothGattServerCallback
import android.bluetooth.BluetoothGattService
import android.bluetooth.BluetoothManager
import android.bluetooth.le.AdvertiseCallback
import android.bluetooth.le.AdvertiseData
import android.bluetooth.le.AdvertiseSettings
import android.bluetooth.le.BluetoothLeAdvertiser
import android.content.Context
import android.content.pm.PackageManager
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelUuid
import android.util.Log
import androidx.core.content.ContextCompat
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.UUID

/// BLE GATT server + LocalOnlyHotspot for Android host.
/// Enables iOS clients to discover hotspot credentials via BLE
/// and join the Android-hosted WiFi network for UDP sync.
class BlePlugin : FlutterPlugin {
    companion object {
        private const val TAG = "BlePlugin"
        private const val METHOD_CH = "crowd/ble"
        private const val EVENT_CH = "crowd/ble_events"

        // GATT service: Android host exposes hotspot + room info
        val SERVICE_UUID: UUID = UUID.fromString("a1b2c3d4-e5f6-7890-abcd-ef1234567890")
        val INFO_CHAR_UUID: UUID = UUID.fromString("a1b2c3d4-e5f6-7890-abcd-ef1234567891")
    }

    private var methodChannel: MethodChannel? = null
    private var eventChannel: EventChannel? = null
    private var eventSink: EventChannel.EventSink? = null

    private var context: Context? = null
    private var bluetoothManager: BluetoothManager? = null
    private var bluetoothAdapter: BluetoothAdapter? = null

    private var gattServer: BluetoothGattServer? = null
    private var advertiser: BluetoothLeAdvertiser? = null
    private var hotspotReservation: WifiManager.LocalOnlyHotspotReservation? = null

    private val mainHandler = Handler(Looper.getMainLooper())

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        bluetoothManager =
            context?.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
        bluetoothAdapter = bluetoothManager?.adapter

        methodChannel = MethodChannel(binding.binaryMessenger, METHOD_CH)
        methodChannel?.setMethodCallHandler(::onMethodCall)

        eventChannel = EventChannel(binding.binaryMessenger, EVENT_CH)
        eventChannel?.setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, sink: EventChannel.EventSink?) {
                eventSink = sink
            }
            override fun onCancel(arguments: Any?) { eventSink = null }
        })
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        cleanup()
        methodChannel?.setMethodCallHandler(null)
        methodChannel = null
        eventChannel?.setStreamHandler(null)
        eventChannel = null
    }

    private fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "startHotspot" -> startHotspot(result)
            "stopHotspot" -> { stopHotspot(); result.success(null) }
            "startAdvertising" -> {
                val ssid = call.argument<String>("ssid") ?: ""
                val passphrase = call.argument<String>("passphrase") ?: ""
                val roomId = call.argument<String>("roomId") ?: ""
                startAdvertising(ssid, passphrase, roomId, result)
            }
            "stopAdvertising" -> { stopAdvertising(); result.success(null) }
            else -> result.notImplemented()
        }
    }

    // ─── LocalOnlyHotspot ────────────────────────────────────────────────────

    private fun startHotspot(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            result.error("UNSUPPORTED", "Requires Android 8+", null)
            return
        }
        val ctx = context ?: run { result.error("NO_CTX", null, null); return }
        val wifi = ctx.getSystemService(Context.WIFI_SERVICE) as? WifiManager
            ?: run { result.error("NO_WIFI", null, null); return }

        hotspotReservation?.close()
        hotspotReservation = null

        wifi.startLocalOnlyHotspot(object : WifiManager.LocalOnlyHotspotCallback() {
            override fun onStarted(reservation: WifiManager.LocalOnlyHotspotReservation) {
                hotspotReservation = reservation
                val cfg = reservation.wifiConfiguration
                val ssid = cfg?.SSID?.trim('"') ?: "CrowdHotspot"
                val pass = cfg?.preSharedKey?.trim('"') ?: ""
                Log.d(TAG, "LocalOnlyHotspot started: $ssid")
                mainHandler.post { result.success(mapOf("ssid" to ssid, "passphrase" to pass)) }
            }
            override fun onFailed(reason: Int) {
                Log.e(TAG, "LocalOnlyHotspot failed: $reason")
                mainHandler.post { result.error("HOTSPOT_FAILED", "reason=$reason", null) }
            }
        }, mainHandler)
    }

    private fun stopHotspot() {
        hotspotReservation?.close()
        hotspotReservation = null
    }

    // ─── BLE GATT server + advertiser ────────────────────────────────────────

    private fun startAdvertising(
        ssid: String, passphrase: String, roomId: String, result: MethodChannel.Result
    ) {
        val adapter = bluetoothAdapter
        if (adapter == null || !adapter.isEnabled) {
            result.error("BT_OFF", "Bluetooth not enabled", null)
            return
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val ctx = context ?: run { result.error("NO_CTX", null, null); return }
            if (ContextCompat.checkSelfPermission(ctx, Manifest.permission.BLUETOOTH_ADVERTISE)
                != PackageManager.PERMISSION_GRANTED) {
                result.error("NO_PERM", "BLUETOOTH_ADVERTISE not granted", null)
                return
            }
        }

        // Setup GATT server with room info
        setupGattServer(ssid, passphrase, roomId)

        advertiser = adapter.bluetoothLeAdvertiser
        if (advertiser == null) {
            result.error("NO_ADV", "BLE advertising not supported", null)
            return
        }

        val settings = AdvertiseSettings.Builder()
            .setAdvertiseMode(AdvertiseSettings.ADVERTISE_MODE_LOW_LATENCY)
            .setConnectable(true)
            .setTimeout(0)
            .setTxPowerLevel(AdvertiseSettings.ADVERTISE_TX_POWER_HIGH)
            .build()

        val data = AdvertiseData.Builder()
            .addServiceUuid(ParcelUuid(SERVICE_UUID))
            .setIncludeDeviceName(false)
            .build()

        advertiser?.startAdvertising(settings, data, advertiseCallback)
        Log.d(TAG, "BLE advertising started for room: $roomId")
        result.success(true)
    }

    private fun setupGattServer(ssid: String, passphrase: String, roomId: String) {
        val ctx = context ?: return
        gattServer?.close()

        val service = BluetoothGattService(
            SERVICE_UUID, BluetoothGattService.SERVICE_TYPE_PRIMARY
        )
        // Pack info as "ssid|passphrase|roomId" into a single characteristic
        val infoChar = BluetoothGattCharacteristic(
            INFO_CHAR_UUID,
            BluetoothGattCharacteristic.PROPERTY_READ,
            BluetoothGattCharacteristic.PERMISSION_READ
        )
        infoChar.setValue("$ssid|$passphrase|$roomId")
        service.addCharacteristic(infoChar)

        gattServer = bluetoothManager?.openGattServer(ctx, object : BluetoothGattServerCallback() {
            override fun onCharacteristicReadRequest(
                device: BluetoothDevice, requestId: Int, offset: Int,
                characteristic: BluetoothGattCharacteristic
            ) {
                val value = characteristic.value ?: ByteArray(0)
                val chunk = if (offset < value.size) value.copyOfRange(offset, value.size)
                            else ByteArray(0)
                gattServer?.sendResponse(
                    device, requestId, BluetoothGatt.GATT_SUCCESS, offset, chunk
                )
            }
        })
        gattServer?.addService(service)
    }

    private val advertiseCallback = object : AdvertiseCallback() {
        override fun onStartSuccess(settingsInEffect: AdvertiseSettings?) {
            Log.d(TAG, "BLE advertise success")
        }
        override fun onStartFailure(errorCode: Int) {
            Log.e(TAG, "BLE advertise failed: $errorCode")
            mainHandler.post {
                eventSink?.success(mapOf("type" to "advertiseError", "code" to errorCode))
            }
        }
    }

    private fun stopAdvertising() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val ctx = context ?: return
            if (ContextCompat.checkSelfPermission(ctx, Manifest.permission.BLUETOOTH_ADVERTISE)
                != PackageManager.PERMISSION_GRANTED) return
        }
        try { advertiser?.stopAdvertising(advertiseCallback) } catch (_: Exception) {}
        gattServer?.close()
        gattServer = null
        advertiser = null
    }

    private fun cleanup() {
        stopAdvertising()
        stopHotspot()
    }
}
