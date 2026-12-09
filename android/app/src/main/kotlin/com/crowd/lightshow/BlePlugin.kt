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
import android.os.HandlerThread
import android.os.Looper
import android.os.ParcelUuid
import android.util.Log
import androidx.annotation.RequiresApi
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
        private const val GATT_RETRY_COOLDOWN_MS = 10_000L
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
    private var hotspotGen = 0
    private var hotspotRequestInFlight = false

    // BLE central — unified scanner for Android hotspot hosts + iOS Crowd hosts.
    // A single scanner prevents duplicate GATT connections when both scan active.
    private var unifiedScanner: BluetoothLeScanner? = null
    private var unifiedScanCallback: ScanCallback? = null
    // Written from GATT callbacks (binder thread), iterated on main in
    // stopUnifiedScanner — a plain map can throw ConcurrentModificationException.
    private val unifiedGattClients = ConcurrentHashMap<String, BluetoothGatt>()
    private val scannedDevicesAtMs = ConcurrentHashMap<String, Long>()
    private val completedDevices: MutableSet<String> = ConcurrentHashMap.newKeySet()
    @Volatile private var hotspotScanActive = false
    @Volatile private var iosHostScanActive = false

    // Android WiFi join state (workerHandler-owned)
    private var legacyNetId: Int = -1  // API <29: WifiManager.addNetwork id; removed in cleanup
    private var activeNetworkCallback: ConnectivityManager.NetworkCallback? = null
    private var boundNetwork: Network? = null
    private var wifiJoinGen: Int = 0
    private var pendingJoinTimeout: Runnable? = null
    private var pendingJoinCancel: (() -> Unit)? = null

    private val mainHandler = Handler(Looper.getMainLooper())
    private var workerThread: HandlerThread? = null
    private var workerHandler: Handler? = null

    private fun ensureWorkerHandler(): Handler {
        workerHandler?.let { return it }
        val t = HandlerThread("CrowdBle").apply { start() }
        workerThread = t
        return Handler(t.looper).also { workerHandler = it }
    }

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        ensureWorkerHandler()
        try {
            bluetoothManager =
                context?.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
            bluetoothAdapter = bluetoothManager?.adapter
        } catch (t: Throwable) {
            Log.w(TAG, "Bluetooth init failed: ${t.javaClass.simpleName} ${t.message}")
            bluetoothManager = null
            bluetoothAdapter = null
        }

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
        eventSink = null
        methodChannel?.setMethodCallHandler(null)
        methodChannel = null
        eventChannel?.setStreamHandler(null)
        eventChannel = null
        val t = workerThread
        val h = workerHandler
        workerHandler = null
        workerThread = null
        if (h != null && t != null) {
            h.post {
                cleanup()
                t.quitSafely()
            }
        } else {
            cleanup()
        }
    }

    private fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val h = ensureWorkerHandler()
        when (call.method) {
            "startHotspot" -> h.post { startHotspot(result) }
            "stopHotspot" -> {
                h.post { stopHotspot() }
                result.success(null)
            }
            "startAdvertising" -> {
                val ssid = call.argument<String>("ssid") ?: ""
                val passphrase = call.argument<String>("passphrase") ?: ""
                val roomId = call.argument<String>("roomId") ?: ""
                h.post { startAdvertising(ssid, passphrase, roomId, result) }
            }
            "stopAdvertising" -> {
                h.post { stopAdvertising() }
                result.success(null)
            }
            "startScanning" -> h.post { startScanning(result) }
            "stopScanning" -> {
                h.post { stopScanning() }
                result.success(null)
            }
            "startScanningForIosHost" -> h.post { startScanningForIosHost(result) }
            "stopScanningForIosHost" -> {
                h.post { stopScanningForIosHost() }
                result.success(null)
            }
            "joinNetwork" -> {
                val ssid       = call.argument<String>("ssid") ?: ""
                val passphrase = call.argument<String>("passphrase") ?: ""
                val allowApi29 = call.argument<Boolean>("allowApi29") ?: false
                val timeoutMs  = (call.argument<Int>("timeoutMs") ?: 20_000).coerceIn(5_000, 30_000)
                h.post { joinNetwork(ssid, passphrase, allowApi29, timeoutMs, result) }
            }
            "leaveNetwork" -> {
                h.post { releaseBoundNetwork() }
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun postSuccess(result: MethodChannel.Result, value: Any?) {
        mainHandler.post { result.success(value) }
    }

    private fun postError(result: MethodChannel.Result, code: String, message: String?, details: Any? = null) {
        mainHandler.post { result.error(code, message, details) }
    }

    // ─── LocalOnlyHotspot ────────────────────────────────────────────────────

    private fun startHotspot(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            postError(result, "UNSUPPORTED", "Requires Android 8+")
            return
        }
        val ctx = context ?: run { postError(result, "NO_CTX", null); return }
        if (hotspotRequestInFlight) {
            postError(result, "HOTSPOT_IN_FLIGHT", "LocalOnlyHotspot request already in progress")
            return
        }
        val wifi = try {
            ctx.getSystemService(Context.WIFI_SERVICE) as? WifiManager
        } catch (_: Throwable) { null }
            ?: run { postError(result, "NO_WIFI", null); return }

        try { hotspotReservation?.close() } catch (_: Throwable) {}
        hotspotReservation = null
        val myGen = ++hotspotGen

        // LocalOnlyHotspotCallback can call onFailed after onStarted (e.g. the
        // hotspot is torn down for tethering); a second reply crashes Flutter.
        // Deliver callbacks on the active CrowdBle workerHandler so reservation
        // lifetime stays serialized with stopHotspot()/cleanup(); abort if detached
        // rather than respawning a new HandlerThread.
        val cbHandler = workerHandler
            ?: run { postError(result, "DETACHED", "BlePlugin detached"); return }
        val replied = AtomicBoolean(false)
        var mine: WifiManager.LocalOnlyHotspotReservation? = null
        hotspotRequestInFlight = true
        try {
            wifi.startLocalOnlyHotspot(object : WifiManager.LocalOnlyHotspotCallback() {
                override fun onStarted(reservation: WifiManager.LocalOnlyHotspotReservation) {
                    if (myGen == hotspotGen) hotspotRequestInFlight = false
                    if (myGen != hotspotGen || replied.getAndSet(true)) {
                        try { reservation.close() } catch (_: Throwable) {}
                        return
                    }
                    mine = reservation
                    hotspotReservation = reservation
                    val cfg = reservation.wifiConfiguration
                    val ssid = cfg?.SSID?.trim('"') ?: "CrowdHotspot"
                    val pass = cfg?.preSharedKey?.trim('"') ?: ""
                    Log.d(TAG, "LocalOnlyHotspot started")
                    postSuccess(result, mapOf("ssid" to ssid, "passphrase" to pass))
                }
                override fun onFailed(reason: Int) {
                    if (myGen == hotspotGen) hotspotRequestInFlight = false
                    Log.e(TAG, "LocalOnlyHotspot failed: $reason")
                    // Only forget our own reservation: a late failure of an old
                    // callback must not orphan a newer hotspot that stopHotspot()
                    // would then never close.
                    if (mine != null && hotspotReservation === mine) hotspotReservation = null
                    if (replied.getAndSet(true)) return
                    postError(result, "HOTSPOT_FAILED", "reason=$reason")
                }
            }, cbHandler)
        } catch (t: Throwable) {
            hotspotRequestInFlight = false
            Log.w(TAG, "startLocalOnlyHotspot failed: ${t.javaClass.simpleName} ${t.message}")
            if (!replied.getAndSet(true)) {
                postError(result, "HOTSPOT_FAILED", t.message)
            }
        }
    }

    private fun stopHotspot() {
        hotspotGen++
        hotspotRequestInFlight = false
        try { hotspotReservation?.close() } catch (_: Throwable) {}
        hotspotReservation = null
    }

    // ─── BLE GATT server + advertiser ────────────────────────────────────────

    private fun startAdvertising(
        ssid: String, passphrase: String, roomId: String, result: MethodChannel.Result
    ) {
        val adapter = try { bluetoothManager?.adapter ?: bluetoothAdapter } catch (_: Throwable) { null }
        val enabled = try { adapter?.isEnabled == true } catch (_: Throwable) { false }
        if (adapter == null || !enabled) {
            postError(result, "BT_OFF", "Bluetooth not enabled")
            return
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val ctx = context ?: run { postError(result, "NO_CTX", null); return }
            if (ContextCompat.checkSelfPermission(ctx, Manifest.permission.BLUETOOTH_ADVERTISE)
                != PackageManager.PERMISSION_GRANTED) {
                postError(result, "NO_PERM", "BLUETOOTH_ADVERTISE not granted")
                return
            }
        }

        try {
            // Setup GATT server with room info
            setupGattServer(ssid, passphrase, roomId)

            val adv = adapter.bluetoothLeAdvertiser
            advertiser = adv
            if (adv == null) {
                postError(result, "NO_ADV", "BLE advertising not supported")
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

            adv.startAdvertising(settings, data, advertiseCallback)
            Log.d(TAG, "BLE advertising started for room: $roomId")
            postSuccess(result, true)
        } catch (t: Throwable) {
            Log.w(TAG, "startAdvertising failed: ${t.javaClass.simpleName} ${t.message}")
            postError(result, "BT_ERROR", t.message)
        }
    }

    private fun setupGattServer(ssid: String, passphrase: String, roomId: String) {
        val ctx = context ?: return
        try { gattServer?.close() } catch (_: Throwable) {}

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
                try {
                    gattServer?.sendResponse(
                        device, requestId, BluetoothGatt.GATT_SUCCESS, offset, chunk
                    )
                } catch (_: Throwable) {}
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
        try { advertiser?.stopAdvertising(advertiseCallback) } catch (_: Throwable) {}
        try { gattServer?.close() } catch (_: Throwable) {}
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
            postError(result, "NO_SCANNER", "BLE scanner unavailable"); return
        }
        Log.d(TAG, "BLE hotspot scanning enabled")
        postSuccess(result, true)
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
            postError(result, "NO_SCANNER", "BLE scanner unavailable"); return
        }
        Log.d(TAG, "BLE iOS host scanning enabled")
        postSuccess(result, true)
    }

    private fun stopScanningForIosHost() {
        iosHostScanActive = false
        if (!hotspotScanActive) stopUnifiedScanner()
    }

    private fun ensureScanPermission(result: MethodChannel.Result): Boolean {
        val adapter = try {
            bluetoothManager?.adapter ?: bluetoothAdapter
        } catch (_: Throwable) { null }
        val enabled = try { adapter?.isEnabled == true } catch (_: Throwable) { false }
        if (adapter == null || !enabled) {
            postError(result, "BT_OFF", "Bluetooth not enabled"); return false
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val ctx = context ?: run { postError(result, "NO_CTX", null); return false }
            if (ContextCompat.checkSelfPermission(ctx, Manifest.permission.BLUETOOTH_SCAN)
                != PackageManager.PERMISSION_GRANTED) {
                postError(result, "NO_PERM", "BLUETOOTH_SCAN not granted"); return false
            }
        }
        return true
    }

    private fun startUnifiedScanner(): Boolean {
        return try {
            val adapter = bluetoothManager?.adapter ?: bluetoothAdapter ?: return false
            scannedDevicesAtMs.clear()
            completedDevices.clear()
            val scanner = adapter.bluetoothLeScanner ?: return false
            unifiedScanner = scanner

            val filter   = ScanFilter.Builder().setServiceUuid(ParcelUuid(SERVICE_UUID)).build()
            val settings = ScanSettings.Builder().setScanMode(ScanSettings.SCAN_MODE_LOW_LATENCY).build()

            val cb = object : ScanCallback() {
                override fun onScanResult(callbackType: Int, scanResult: ScanResult) {
                    val device = scanResult.device ?: return
                    if (completedDevices.contains(device.address) ||
                        unifiedGattClients.containsKey(device.address)
                    ) {
                        return
                    }
                    val now = System.currentTimeMillis()
                    val prev = scannedDevicesAtMs[device.address]
                    if (prev != null && now - prev < GATT_RETRY_COOLDOWN_MS) return
                    scannedDevicesAtMs[device.address] = now
                    val ctx = context ?: return
                    Log.d(TAG, "Crowd device candidate: ${device.address}")
                    // Scan callback, not a method handler: a SecurityException here
                    // (BLUETOOTH_CONNECT denied — only SCAN is checked) would crash.
                    try {
                        device.connectGatt(ctx, false, unifiedGattCallback)
                    } catch (e: Throwable) {
                        Log.w(TAG, "connectGatt failed: ${e.message}")
                    }
                }
                override fun onScanFailed(errorCode: Int) {
                    Log.e(TAG, "Unified BLE scan failed: $errorCode")
                    val self = this
                    workerHandler?.post {
                        if (unifiedScanCallback === self) {
                            unifiedScanCallback = null
                            unifiedScanner = null
                            hotspotScanActive = false
                            iosHostScanActive = false
                        }
                    }
                }
            }
            unifiedScanCallback = cb
            scanner.startScan(listOf(filter), settings, cb)
            Log.d(TAG, "Unified BLE scanner started")
            true
        } catch (t: Throwable) {
            Log.w(TAG, "startUnifiedScanner failed: ${t.javaClass.simpleName} ${t.message}")
            unifiedScanCallback = null
            unifiedScanner = null
            false
        }
    }

    private fun stopUnifiedScanner() {
        unifiedScanCallback?.let { try { unifiedScanner?.stopScan(it) } catch (_: Throwable) {} }
        unifiedScanCallback = null
        unifiedScanner = null
        for ((_, gatt) in unifiedGattClients) {
            try { gatt.disconnect() } catch (_: Throwable) {}
            try { gatt.close()     } catch (_: Throwable) {}
        }
        unifiedGattClients.clear()
        scannedDevicesAtMs.clear()
        completedDevices.clear()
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
                    completedDevices.add(gatt.device.address)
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
                    completedDevices.add(gatt.device.address)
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
    // API 29+: WifiNetworkSpecifier (gated behind allowApi29=true so passive
    // discovery never pops surprise OS pickers). Bound process network persists
    // across scanning teardown until explicit leaveNetwork() or cleanup().
    // API <29: deprecated WifiManager.addNetwork (no dialog, WPA2 PSK).

    private fun isValidWifiCreds(ssid: String, passphrase: String): Boolean {
        val ssidBytes = ssid.toByteArray(Charsets.UTF_8).size
        if (ssidBytes !in 1..32) return false
        if (passphrase.isNotEmpty()) {
            val passBytes = passphrase.toByteArray(Charsets.UTF_8).size
            if (passBytes !in 8..63) return false
        }
        return true
    }

    private fun joinNetwork(
        ssid: String,
        passphrase: String,
        allowApi29: Boolean,
        timeoutMs: Int,
        result: MethodChannel.Result,
    ) {
        val ctx = context ?: run { postSuccess(result, false); return }
        if (!isValidWifiCreds(ssid, passphrase)) {
            postSuccess(result, false)
            return
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            if (!allowApi29) {
                postSuccess(result, false)
                return
            }
            joinNetworkApi29(ctx, ssid, passphrase, timeoutMs, result)
        } else {
            @Suppress("DEPRECATION")
            joinNetworkLegacy(ctx, ssid, passphrase, result)
        }
    }

    @RequiresApi(Build.VERSION_CODES.Q)
    private fun joinNetworkApi29(
        ctx: Context,
        ssid: String,
        passphrase: String,
        timeoutMs: Int,
        result: MethodChannel.Result,
    ) {
        releaseBoundNetwork()
        val cm = try {
            ctx.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
        } catch (_: Throwable) { null }
            ?: run { postSuccess(result, false); return }
        val cbHandler = workerHandler ?: run { postSuccess(result, false); return }

        val myGen = ++wifiJoinGen
        val replied = AtomicBoolean(false)

        val specifierBuilder = WifiNetworkSpecifier.Builder().setSsid(ssid)
        if (passphrase.isNotEmpty()) {
            specifierBuilder.setWpa2Passphrase(passphrase)
        }
        val request = NetworkRequest.Builder()
            .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
            .removeCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            .setNetworkSpecifier(specifierBuilder.build())
            .build()

        pendingJoinCancel = {
            if (replied.compareAndSet(false, true)) {
                postSuccess(result, false)
            }
        }

        val timeoutRunnable = Runnable {
            if (myGen == wifiJoinGen && !replied.get()) {
                Log.w(TAG, "WifiNetworkSpecifier join timed out for ssid=$ssid")
                releaseBoundNetwork()
            }
        }
        pendingJoinTimeout = timeoutRunnable
        cbHandler.postDelayed(timeoutRunnable, timeoutMs.toLong())

        val cb = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                if (myGen != wifiJoinGen) {
                    try { cm.unregisterNetworkCallback(this) } catch (_: Throwable) {}
                    return
                }
                pendingJoinTimeout?.let { cbHandler.removeCallbacks(it) }
                pendingJoinTimeout = null
                pendingJoinCancel = null
                try {
                    cm.bindProcessToNetwork(network)
                    boundNetwork = network
                    if (replied.compareAndSet(false, true)) {
                        postSuccess(result, true)
                    }
                } catch (t: Throwable) {
                    Log.w(TAG, "bindProcessToNetwork failed: ${t.message}")
                    releaseBoundNetwork()
                    if (replied.compareAndSet(false, true)) {
                        postSuccess(result, false)
                    }
                }
            }

            override fun onUnavailable() {
                if (myGen != wifiJoinGen) {
                    return
                }
                pendingJoinTimeout?.let { cbHandler.removeCallbacks(it) }
                pendingJoinTimeout = null
                activeNetworkCallback = null
                pendingJoinCancel = null
                if (replied.compareAndSet(false, true)) {
                    postSuccess(result, false)
                }
            }

            override fun onLost(network: Network) {
                if (boundNetwork == network) {
                    try { cm.bindProcessToNetwork(null) } catch (_: Throwable) {}
                    boundNetwork = null
                }
            }
        }
        activeNetworkCallback = cb

        try {
            cm.requestNetwork(request, cb, cbHandler)
        } catch (t: Throwable) {
            Log.w(TAG, "requestNetwork failed: ${t.javaClass.simpleName} ${t.message}")
            releaseBoundNetwork()
            if (replied.compareAndSet(false, true)) {
                postSuccess(result, false)
            }
        }
    }

    private fun releaseBoundNetwork() {
        wifiJoinGen++
        pendingJoinTimeout?.let { workerHandler?.removeCallbacks(it) }
        pendingJoinTimeout = null
        pendingJoinCancel?.invoke()
        pendingJoinCancel = null

        val ctx = context ?: return
        val cm = try {
            ctx.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
        } catch (_: Throwable) { null }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && cm != null && boundNetwork != null) {
            try { cm.bindProcessToNetwork(null) } catch (_: Throwable) {}
        }
        boundNetwork = null
        activeNetworkCallback?.let { cb ->
            try { cm?.unregisterNetworkCallback(cb) } catch (_: Throwable) {}
        }
        activeNetworkCallback = null
    }

    @Suppress("DEPRECATION")
    private fun joinNetworkLegacy(
        ctx: Context, ssid: String, passphrase: String, result: MethodChannel.Result
    ) {
        try {
            val wifi = ctx.getSystemService(Context.WIFI_SERVICE) as? WifiManager
            if (wifi == null) { postSuccess(result, false); return }
            val conf = android.net.wifi.WifiConfiguration()
            conf.SSID = "\"$ssid\""
            conf.preSharedKey = "\"$passphrase\""
            val netId = wifi.addNetwork(conf)
            if (netId == -1) { postSuccess(result, false); return }
            legacyNetId = netId
            wifi.disconnect()
            val enabled = wifi.enableNetwork(netId, true)
            wifi.reconnect()
            postSuccess(result, enabled)
        } catch (t: Throwable) {
            Log.w(TAG, "joinNetworkLegacy failed: ${t.javaClass.simpleName} ${t.message}")
            postSuccess(result, false)
        }
    }

    private fun cleanup() {
        stopAdvertising()
        stopHotspot()
        stopUnifiedScanner()
        releaseBoundNetwork()
        val ctx = context
        // Remove stored legacy network profile so credentials don't persist on device.
        if (legacyNetId != -1) {
            try {
                val wifi = ctx?.getSystemService(Context.WIFI_SERVICE) as? WifiManager
                @Suppress("DEPRECATION")
                wifi?.removeNetwork(legacyNetId)
            } catch (_: Throwable) {}
            legacyNetId = -1
        }
    }
}
