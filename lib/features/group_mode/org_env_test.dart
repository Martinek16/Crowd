import 'dart:async';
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
  final int estimatedCapacity;
  final List<String> warnings;

  const EnvCheckResult({
    required this.micOk,
    required this.nanAvailable,
    required this.wifiOk,
    required this.estimatedCapacity,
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
          ? 'Ready – no router needed'
          : 'Not available – WiFi required',
    );
    emit();

    // ── Step 3: Network (WiFi/UDP) ────────────────────────────────────────────
    steps[2] = steps[2].copyWith(status: EnvCheckStatus.running);
    emit();

    final wifiOk = await ConnectivityChecker.hasLocalNetwork();
    final netStatus = (wifiOk || nanAvailable)
        ? EnvCheckStatus.ok
        : EnvCheckStatus.warning;
    steps[2] = steps[2].copyWith(
      status: netStatus,
      detail: wifiOk
          ? 'Local network available'
          : (nanAvailable ? 'Via NAN only (no router)' : 'No network detected'),
    );
    emit();

    // ── Step 4: Capacity estimate ─────────────────────────────────────────────
    steps[3] = steps[3].copyWith(status: EnvCheckStatus.running);
    emit();
    await Future<void>.delayed(const Duration(milliseconds: 200));

    final capacity = nanAvailable ? 100 : (wifiOk ? 100 : 5);
    final warnings = <String>[];
    if (!nanAvailable) warnings.add('No Wi-Fi Aware – max ~30 devices on WiFi');
    if (!wifiOk && !nanAvailable) {
      warnings.add('No network found – BLE fallback only');
    }

    steps[3] = steps[3].copyWith(
      status: EnvCheckStatus.ok,
      detail: '~$capacity devices estimated',
    );
    emit();

    result = EnvCheckResult(
      micOk: micOk,
      nanAvailable: nanAvailable,
      wifiOk: wifiOk,
      estimatedCapacity: capacity,
      warnings: warnings,
    );
    return result!;
  }

  void dispose() {
    _stepsController.close();
  }
}
