package com.crowd.lightshow

import android.Manifest
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothGatt
import android.bluetooth.BluetoothGattCallback
import android.bluetooth.BluetoothGattCharacteristic
import android.bluetooth.BluetoothGattServer
import android.bluetooth.BluetoothGattServerCallback
import android.bluetooth.BluetoothGattService
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.bluetooth.le.AdvertiseCallback
import android.bluetooth.le.AdvertiseData
import android.bluetooth.le.AdvertiseSettings
import android.bluetooth.le.BluetoothLeAdvertiser
import android.bluetooth.le.BluetoothLeScanner
import android.bluetooth.le.ScanCallback
import android.bluetooth.le.ScanFilter
import android.bluetooth.le.ScanResult
import android.bluetooth.le.ScanSettings
import android.content.Context
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.wifi.WifiManager
import android.net.wifi.WifiNetworkSpecifier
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
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicBoolean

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
        // Sprint 6: iOS host exposes this characteristic ("name|roomId")
        val IOS_HOST_CHAR_UUID: UUID = UUID.fromString("a1b2c3d4-e5f6-7890-abcd-ef1234567892")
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

    // BLE central — unified scanner for Android hotspot hosts + iOS Crowd hosts.
    // A single scanner prevents duplicate GATT connections when both scan active.
    private var unifiedScanner: BluetoothLeScanner? = null
    private var unifiedScanCallback: ScanCallback? = null
    // Written from GATT callbacks (binder thread), iterated on main in
    // stopUnifiedScanner — a plain map can throw ConcurrentModificationException.
    private val unifiedGattClients = ConcurrentHashMap<String, BluetoothGatt>()
    private val scannedDevices = mutableSetOf<String>()
    private var hotspotScanActive = false
    private var iosHostScanActive = false

    // Android WiFi join (API 29+: WifiNetworkSpecifier; API <29: deprecated WifiManager)
    private var joinNetworkCallback: ConnectivityManager.NetworkCallback? = null
    private var legacyNetId: Int = -1  // WifiManager.addNetwork id; removed in cleanup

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
            "startScanning"           -> startScanning(result)
            "stopScanning"            -> { stopScanning(); result.success(null) }
            "startScanningForIosHost" -> startScanningForIosHost(result)
            "stopScanningForIosHost"  -> { stopScanningForIosHost(); result.success(null) }
            "joinNetwork" -> {
                val ssid       = call.argument<String>("ssid") ?: ""
                val passphrase = call.argument<String>("passphrase") ?: ""
                joinNetwork(ssid, passphrase, result)
            }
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

        // LocalOnlyHotspotCallback can call onFailed after onStarted (e.g. the
        // hotspot is torn down for tethering); a second reply crashes Flutter.
        val replied = AtomicBoolean(false)
        var mine: WifiManager.LocalOnlyHotspotReservation? = null
        wifi.startLocalOnlyHotspot(object : WifiManager.LocalOnlyHotspotCallback() {
            override fun onStarted(reservation: WifiManager.LocalOnlyHotspotReservation) {
                if (replied.getAndSet(true)) { reservation.close(); return }
                mine = reservation
                hotspotReservation = reservation
                val cfg = reservation.wifiConfiguration
                val ssid = cfg?.SSID?.trim('"') ?: "CrowdHotspot"
                val pass = cfg?.preSharedKey?.trim('"') ?: ""
                Log.d(TAG, "LocalOnlyHotspot started")
                mainHandler.post { result.success(mapOf("ssid" to ssid, "passphrase" to pass)) }
            }
            override fun onFailed(reason: Int) {
                Log.e(TAG, "LocalOnlyHotspot failed: $reason")
                // Only forget our own reservation: a late failure of an old
                // callback must not orphan a newer hotspot that stopHotspot()
                // would then never close.
                if (mine != null && hotspotReservation === mine) hotspotReservation = null
                if (replied.getAndSet(true)) return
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

    // ─── BLE central — unified scanner for Android hotspot + iOS Crowd hosts ──
    // Both device types advertise SERVICE_UUID. A single scanner with one shared
    // device-address set prevents duplicate GATT connections to the same peripheral.
    // onServicesDiscovered checks for INFO_CHAR_UUID (Android) or IOS_HOST_CHAR_UUID (iOS).

    private fun startScanning(result: MethodChannel.Result) {
        if (!ensureScanPermission(result)) return
        hotspotScanActive = true
        if (unifiedScanner == null && !startUnifiedScanner()) {
            hotspotScanActive = false
            result.error("NO_SCANNER", "BLE scanner unavailable", null); return
        }
        Log.d(TAG, "BLE hotspot scanning enabled")
        result.success(true)
    }

    private fun stopScanning() {
        hotspotScanActive = false
        if (!iosHostScanActive) stopUnifiedScanner()
    }

    private fun startScanningForIosHost(result: MethodChannel.Result) {
        if (!ensureScanPermission(result)) return
        iosHostScanActive = true
        if (unifiedScanner == null && !startUnifiedScanner()) {
            iosHostScanActive = false
            result.error("NO_SCANNER", "BLE scanner unavailable", null); return
        }
        Log.d(TAG, "BLE iOS host scanning enabled")
        result.success(true)
    }

    private fun stopScanningForIosHost() {
        iosHostScanActive = false
        if (!hotspotScanActive) stopUnifiedScanner()
    }

    private fun ensureScanPermission(result: MethodChannel.Result): Boolean {
        val adapter = bluetoothAdapter
        if (adapter == null || !adapter.isEnabled) {
            result.error("BT_OFF", "Bluetooth not enabled", null); return false
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val ctx = context ?: run { result.error("NO_CTX", null, null); return false }
            if (ContextCompat.checkSelfPermission(ctx, Manifest.permission.BLUETOOTH_SCAN)
                != PackageManager.PERMISSION_GRANTED) {
                result.error("NO_PERM", "BLUETOOTH_SCAN not granted", null); return false
            }
        }
        return true
    }

    private fun startUnifiedScanner(): Boolean {
        val adapter = bluetoothAdapter ?: return false
        scannedDevices.clear()
        val scanner = adapter.bluetoothLeScanner ?: return false
        unifiedScanner = scanner

        val filter   = ScanFilter.Builder().setServiceUuid(ParcelUuid(SERVICE_UUID)).build()
        val settings = ScanSettings.Builder().setScanMode(ScanSettings.SCAN_MODE_LOW_LATENCY).build()

        unifiedScanCallback = object : ScanCallback() {
            override fun onScanResult(callbackType: Int, scanResult: ScanResult) {
                val device = scanResult.device ?: return
                if (!scannedDevices.add(device.address)) return
                val ctx = context ?: return
                Log.d(TAG, "Crowd device candidate: ${device.address}")
                // Scan callback, not a method handler: a SecurityException here
                // (BLUETOOTH_CONNECT denied — only SCAN is checked) would crash.
                try {
                    device.connectGatt(ctx, false, unifiedGattCallback)
                } catch (e: Exception) {
                    Log.w(TAG, "connectGatt failed: ${e.message}")
                }
            }
            override fun onScanFailed(errorCode: Int) {
                Log.e(TAG, "Unified BLE scan failed: $errorCode")
            }
        }
        scanner.startScan(listOf(filter), settings, unifiedScanCallback!!)
        Log.d(TAG, "Unified BLE scanner started")
        return true
    }

    private fun stopUnifiedScanner() {
        unifiedScanCallback?.let { try { unifiedScanner?.stopScan(it) } catch (_: Exception) {} }
        unifiedScanCallback = null
        unifiedScanner = null
        for ((_, gatt) in unifiedGattClients) {
            try { gatt.disconnect() } catch (_: Exception) {}
            try { gatt.close()     } catch (_: Exception) {}
        }
        unifiedGattClients.clear()
        scannedDevices.clear()
        hotspotScanActive = false
        iosHostScanActive = false
    }

    private val unifiedGattCallback = object : BluetoothGattCallback() {
        override fun onConnectionStateChange(gatt: BluetoothGatt, status: Int, newState: Int) {
            when (newState) {
                BluetoothProfile.STATE_CONNECTED -> {
                    unifiedGattClients[gatt.device.address] = gatt
                    gatt.discoverServices()
                }
                BluetoothProfile.STATE_DISCONNECTED -> {
                    unifiedGattClients.remove(gatt.device.address)
                    gatt.close()
                }
            }
        }

        override fun onServicesDiscovered(gatt: BluetoothGatt, status: Int) {
            if (status != BluetoothGatt.GATT_SUCCESS) { gatt.disconnect(); return }
            val service = gatt.getService(SERVICE_UUID) ?: run { gatt.disconnect(); return }
            // Try Android hotspot characteristic first, then iOS host characteristic.
            val infoChar = service.getCharacteristic(INFO_CHAR_UUID)
            val iosChar  = service.getCharacteristic(IOS_HOST_CHAR_UUID)
            when {
                infoChar != null && hotspotScanActive -> {
                    @Suppress("DEPRECATION") gatt.readCharacteristic(infoChar)
                }
                iosChar != null && iosHostScanActive -> {
                    @Suppress("DEPRECATION") gatt.readCharacteristic(iosChar)
                }
                else -> gatt.disconnect()
            }
        }

        @Deprecated("Deprecated in API 33")
        override fun onCharacteristicRead(
            gatt: BluetoothGatt,
            characteristic: BluetoothGattCharacteristic,
            status: Int
        ) {
            if (status != BluetoothGatt.GATT_SUCCESS) { gatt.disconnect(); return }
            @Suppress("DEPRECATION")
            val raw = characteristic.value ?: run { gatt.disconnect(); return }
            val info = String(raw)
            gatt.disconnect()

            when (characteristic.uuid) {
                INFO_CHAR_UUID -> {
                    val parts = info.split("|")
                    if (parts.size < 3) return
                    val ssid = parts[0]; val passphrase = parts[1]; val roomId = parts[2]
                    Log.i(TAG, "Android hotspot found: roomId=$roomId")
                    mainHandler.post {
                        eventSink?.success(mapOf(
                            "type" to "hotspotFound", "ssid" to ssid,
                            "passphrase" to passphrase, "roomId" to roomId,
                        ))
                    }
                }
                IOS_HOST_CHAR_UUID -> {
                    val parts = info.split("|")
                    if (parts.size < 2) return
                    val name = parts[0]; val roomId = parts[1]
                    Log.i(TAG, "iOS Crowd host found: name=$name roomId=$roomId")
                    mainHandler.post {
                        eventSink?.success(mapOf(
                            "type" to "iosHostFound", "name" to name, "roomId" to roomId,
                        ))
                    }
                }
            }
        }
    }

    // ─── Android WiFi join ───────────────────────────────────────────────────
    // API 29+: WifiNetworkSpecifier — triggers an OS network picker dialog.
    // API <29: deprecated WifiManager.addNetwork (no dialog, WPA2 PSK).

    private fun joinNetwork(ssid: String, passphrase: String, result: MethodChannel.Result) {
        val ctx = context ?: run { result.success(false); return }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            joinNetworkApi29(ctx, ssid, passphrase, result)
        } else {
            @Suppress("DEPRECATION")
            joinNetworkLegacy(ctx, ssid, passphrase, result)
        }
    }

    @Suppress("NewApi")
    private fun joinNetworkApi29(
        ctx: Context, ssid: String, passphrase: String, result: MethodChannel.Result
    ) {
        val specifier = WifiNetworkSpecifier.Builder()
            .setSsid(ssid)
            .setWpa2Passphrase(passphrase)
            .build()
        val request = NetworkRequest.Builder()
            .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
            .setNetworkSpecifier(specifier)
            .build()
        val cm = ctx.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        joinNetworkCallback?.let { try { cm.unregisterNetworkCallback(it) } catch (_: Exception) {} }

        // onAvailable fires again whenever the hotspot drops and comes back;
        // only the first event may answer the method call.
        val replied = AtomicBoolean(false)
        val callback = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                cm.bindProcessToNetwork(network)
                if (!replied.getAndSet(true)) mainHandler.post { result.success(true) }
            }
            override fun onLost(network: Network) {
                // Unpin, or every later socket (Supabase, telemetry) stays bound
                // to a network that no longer exists.
                if (cm.boundNetworkForProcess == network) cm.bindProcessToNetwork(null)
            }
            override fun onUnavailable() {
                if (!replied.getAndSet(true)) mainHandler.post { result.success(false) }
            }
        }
        joinNetworkCallback = callback
        try {
            cm.requestNetwork(request, callback, mainHandler, 15_000)
        } catch (e: Exception) {
            // No CHANGE_NETWORK_STATE in the manifest ⇒ SecurityException.
            Log.w(TAG, "joinNetwork requestNetwork failed: ${e.message}")
            joinNetworkCallback = null
            if (!replied.getAndSet(true)) result.success(false)
        }
    }

    @Suppress("DEPRECATION")
    private fun joinNetworkLegacy(
        ctx: Context, ssid: String, passphrase: String, result: MethodChannel.Result
    ) {
        val wifi = ctx.getSystemService(Context.WIFI_SERVICE) as? WifiManager
        if (wifi == null) { result.success(false); return }
        val conf = android.net.wifi.WifiConfiguration()
        conf.SSID = "\"$ssid\""
        conf.preSharedKey = "\"$passphrase\""
        val netId = wifi.addNetwork(conf)
        if (netId == -1) { result.success(false); return }
        legacyNetId = netId
        wifi.disconnect()
        val enabled = wifi.enableNetwork(netId, true)
        wifi.reconnect()
        result.success(enabled)
    }

    private fun cleanup() {
        stopAdvertising()
        stopHotspot()
        stopUnifiedScanner()
        val ctx = context
        if (ctx != null && joinNetworkCallback != null) {
            val cm = ctx.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
            joinNetworkCallback?.let { try { cm?.unregisterNetworkCallback(it) } catch (_: Exception) {} }
            joinNetworkCallback = null
            try { cm?.bindProcessToNetwork(null) } catch (_: Exception) {}
        }
        // Remove stored legacy network profile so credentials don't persist on device.
        if (legacyNetId != -1) {
            val wifi = ctx?.getSystemService(Context.WIFI_SERVICE) as? WifiManager
            @Suppress("DEPRECATION")
            try { wifi?.removeNetwork(legacyNetId) } catch (_: Exception) {}
            legacyNetId = -1
        }
    }
}
