import 'dart:async';

/// Stage Mode tap gesture (accidental-touch protection).
///
/// One tap does nothing. Two quick taps open the status overlay; one more tap
/// there ends the show (see `ShowStatusOverlay`).
class StageGestureController {
  StageGestureController({
    required this.onOpenStatus,
    this.tapWindow = const Duration(milliseconds: 450),
  });

  final void Function() onOpenStatus;
  final Duration tapWindow;

  int _tapCount = 0;
  Timer? _windowTimer;

  int get pendingTapCount => _tapCount;

  /// Records a single confirmed tap (after edge-guard & hold-to-exit filtering).
  void recordTap() {
    _tapCount++;
    _windowTimer?.cancel();
    if (_tapCount >= 2) {
      _tapCount = 0;
      onOpenStatus();
      return;
    }
    _windowTimer = Timer(tapWindow, reset);
  }

  /// Clears any in-flight tap sequence without firing callbacks.
  void reset() {
    _tapCount = 0;
    _windowTimer?.cancel();
    _windowTimer = null;
  }

  void dispose() => reset();
}
