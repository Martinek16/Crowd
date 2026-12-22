import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/dsp_params.dart';

/// Ends the show when a phone call is accepted (issue-160). Ringing changes
/// nothing: only a connected call counts, and only one that starts during the
/// show, so starting a show while already on a call is left alone.
///
/// `call_exit_enabled`, off until switched on from the fleet config.
class CallWatch {
  CallWatch({required this.isInCall, required this.onCall});

  /// Asks the platform whether a call is connected right now.
  final Future<bool> Function() isInCall;
  final VoidCallback onCall;

  @visibleForTesting
  static bool debugForceEnabled = false;

  static const Duration pollEvery = Duration(seconds: 1);

  Timer? _timer;
  bool? _wasInCall;

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final on = cfgBool(cfg, 'call_exit_enabled');
    if (on != null) on ? start() : stop();
  }

  void startIfForced() {
    if (debugForceEnabled) start();
  }

  void start() => _timer ??= Timer.periodic(pollEvery, (_) => _poll());

  void stop() {
    _timer?.cancel();
    _timer = null;
    _wasInCall = null;
  }

  Future<void> _poll() async {
    final inCall = await isInCall();
    if (_timer == null) return; // stopped while asking
    final started = inCall && _wasInCall == false;
    _wasInCall = inCall;
    if (!started) return;
    stop();
    onCall();
  }
}
