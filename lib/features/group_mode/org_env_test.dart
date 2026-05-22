import 'dart:async';
import 'dart:io';
import 'package:permission_handler/permission_handler.dart';
import '../../core/connectivity_checker.dart';
import '../../platform/channels/wifi_aware_channel.dart';

enum EnvCheckStatus { pending, running, ok, warning, fail }

class EnvCheckStep {
  final String label;
  final EnvCheckStatus status;
  final String? detail;

  const EnvCheckStep({
    required this.label,
    required this.status,
    this.detail,
  });

  EnvCheckStep copyWith({EnvCheckStatus? status, String? detail}) =>
      EnvCheckStep(
        label: label,
        status: status ?? this.status,
        detail: detail ?? this.detail,
      );
}

class EnvCheckResult {
  final bool micOk;
  final bool nanAvailable;
  final bool wifiOk;
  final bool broadcastOk;
  final bool udpPortOk;

  /// Realistic estimated max devices for this environment.
  final int estimatedCapacity;

  /// Recommended maxGuests setting based on infrastructure quality.
  final int recommendedMaxGuests;

  /// Transport description shown to the organiser.
  final String transportSummary;

  /// Actionable warnings (shown below the start button).
  final List<String> warnings;

  const EnvCheckResult({
    required this.micOk,
    required this.nanAvailable,
    required this.wifiOk,
    required this.broadcastOk,
    required this.udpPortOk,
    required this.estimatedCapacity,
    required this.recommendedMaxGuests,
    required this.transportSummary,
    required this.warnings,
  });

  /// Start event is possible even without mic (user will be prompted at start).
  /// Only fail if there is absolutely no transport available.
  bool get canStart => nanAvailable || wifiOk;
}

class OrgEnvTester {
  final WifiAwareChannel _wifiAware;
  final _stepsController =
      StreamController<List<EnvCheckStep>>.broadcast();

  Stream<List<EnvCheckStep>> get steps => _stepsController.stream;
  EnvCheckResult? result;

  OrgEnvTester(this._wifiAware);

  Future<EnvCheckResult> run() async {
    final steps = [
      const EnvCheckStep(label: 'Microphone',  status: EnvCheckStatus.pending),
      const EnvCheckStep(label: 'Wi-Fi Aware', status: EnvCheckStatus.pending),
      const EnvCheckStep(label: 'Network',     status: EnvCheckStatus.pending),
      const EnvCheckStep(label: 'UDP port',    status: EnvCheckStatus.pending),
      const EnvCheckStep(label: 'Capacity',    status: EnvCheckStatus.pending),
    ];

    void emit() {
      if (!_stepsController.isClosed) _stepsController.add(List.from(steps));
    }

    emit();

    // ── Step 1: Microphone ────────────────────────────────────────────────────
    steps[0] = steps[0].copyWith(status: EnvCheckStatus.running);
    emit();
    await Future<void>.delayed(const Duration(milliseconds: 250));

    final micStatus = await Permission.microphone.status;
    final micOk = micStatus.isGranted;
    steps[0] = steps[0].copyWith(
      status: micOk ? EnvCheckStatus.ok : EnvCheckStatus.warning,
      detail: micOk ? 'Available' : 'Not granted – will prompt on start',
    );
    emit();

    // ── Step 2: Wi-Fi Aware (NAN) ─────────────────────────────────────────────
    steps[1] = steps[1].copyWith(status: EnvCheckStatus.running);
    emit();

    bool nanAvailable = false;
    try {
      nanAvailable = await _wifiAware.isSupported();
    } catch (_) {}

    steps[1] = steps[1].copyWith(
      status: nanAvailable ? EnvCheckStatus.ok : EnvCheckStatus.warning,
      detail: nanAvailable
          ? 'Ready – direct P2P, no router needed'
          : Platform.isIOS
              ? 'iPhone 12+ only (iOS 14.1+)'
              : 'Not available – requires Android 10+ with NAN hardware',
    );
    emit();

    // ── Step 3: Network (WiFi/UDP) ────────────────────────────────────────────
    steps[2] = steps[2].copyWith(status: EnvCheckStatus.running);
    emit();

    final wifiOk = await ConnectivityChecker.hasLocalNetwork();
    final broadcastOk = wifiOk ? await ConnectivityChecker.canBroadcast() : false;

    final netStatus = (wifiOk || nanAvailable)
        ? EnvCheckStatus.ok
        : EnvCheckStatus.fail;

    String netDetail;
    if (wifiOk && nanAvailable) {
      netDetail = 'WiFi + NAN – best configuration';
    } else if (wifiOk) {
      netDetail = 'WiFi available – unicast transport ready';
    } else if (nanAvailable) {
      netDetail = 'NAN only – no router (reduced capacity)';
    } else {
      netDetail = 'No network – BLE hotspot fallback only';
    }

    steps[2] = steps[2].copyWith(status: netStatus, detail: netDetail);
    emit();

    // ── Step 4: UDP port 4444 ─────────────────────────────────────────────────
    steps[3] = steps[3].copyWith(status: EnvCheckStatus.running);
    emit();
    await Future<void>.delayed(const Duration(milliseconds: 150));

    bool udpPortOk = false;
    String udpDetail;
    try {
      final sock = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 4444);
      sock.close();
      udpPortOk = true;
      udpDetail = 'Port 4444 UDP available';
    } catch (_) {
      // Port might already be bound by our own UdpTransport — that's fine.
      // Try binding on port 0 (any) to verify UDP sockets work at all.
      try {
        final sock = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
        sock.close();
        udpPortOk = true;
        udpDetail = 'Port 4444 in use (likely by app) – OK';
      } catch (_) {
        udpDetail = 'UDP unavailable – firewall may block guests';
      }
    }

    steps[3] = steps[3].copyWith(
      status: udpPortOk ? EnvCheckStatus.ok : EnvCheckStatus.warning,
      detail: udpDetail,
    );
    emit();

    // ── Step 5: Capacity estimate ─────────────────────────────────────────────
    steps[4] = steps[4].copyWith(status: EnvCheckStatus.running);
    emit();
    await Future<void>.delayed(const Duration(milliseconds: 200));

    final warnings = <String>[];
    int capacity;
    int recommended;
    String transportSummary;

    if (nanAvailable && wifiOk) {
      // Best case: NAN data path for first 4–8, UDP unicast for the rest.
      capacity = 150;
      recommended = 100;
      transportSummary = 'NAN (first 4–8 devices, 40 Hz) + WiFi unicast (rest, 40 Hz)';
      if (!broadcastOk) {
        warnings.add('UDP broadcast disabled – discovery relies on mDNS unicast');
      }
    } else if (nanAvailable && !wifiOk) {
      // NAN only: 4–8 get full quality, beyond that NAN messages at 5 Hz.
      capacity = 50;
      recommended = 30;
      transportSummary = 'NAN data path (4–8 devices, 40 Hz) + NAN messages (rest, 5 Hz)';
      warnings.add('No WiFi – guests beyond 8 sync at 5 Hz (reduced quality)');
      warnings.add('Connect to WiFi to support larger groups at full quality');
    } else if (wifiOk) {
      // WiFi only: UDP unicast (mDNS) or broadcast.
      if (broadcastOk) {
        capacity = 100;
        recommended = 80;
        transportSummary = 'WiFi unicast (mDNS discovered) + broadcast fallback';
      } else {
        capacity = 30;
        recommended = 20;
        transportSummary = 'WiFi broadcast only (mDNS discovery unavailable)';
        warnings.add('Broadcast-only mode – some access points throttle or block broadcast');
        warnings.add('Max reliable capacity ~20–30 on most consumer APs');
      }
      if (!nanAvailable) {
        warnings.add('No Wi-Fi Aware – cross-device latency ~1–10 ms instead of <1 ms');
      }
    } else {
      // Offline: BLE hotspot only.
      capacity = 8;
      recommended = 8;
      transportSummary = 'BLE hotspot offline fallback (Android host only)';
      warnings.add('No WiFi or NAN found – BLE hotspot supports max ~8 devices');
      warnings.add('Connect to WiFi or use an Android device for better capacity');
    }

    if (!udpPortOk) {
      warnings.add('UDP port 4444 may be blocked – guests might not receive sync');
    }
    if (!micOk) {
      warnings.add('Microphone permission missing – beat detection will be unavailable');
    }

    steps[4] = steps[4].copyWith(
      status: warnings.any((w) => w.contains('blocked') || w.contains('No WiFi'))
          ? EnvCheckStatus.warning
          : EnvCheckStatus.ok,
      detail: '~$capacity devices · recommended max: $recommended',
    );
    emit();

    result = EnvCheckResult(
      micOk: micOk,
      nanAvailable: nanAvailable,
      wifiOk: wifiOk,
      broadcastOk: broadcastOk,
      udpPortOk: udpPortOk,
      estimatedCapacity: capacity,
      recommendedMaxGuests: recommended,
      transportSummary: transportSummary,
      warnings: warnings,
    );
    return result!;
  }

  void dispose() {
    _stepsController.close();
  }
}
