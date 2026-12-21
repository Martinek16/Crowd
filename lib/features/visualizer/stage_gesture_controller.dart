import 'dart:async';

/// Stage Mode tap gesture hierarchy (accidental-touch protection).
///
/// - **1× tap:** Does nothing (no UI, no feedback).
/// - **2× tap:** Briefly reveals status only (active session / connection),
///   fired after [tapWindow] expires without a 3rd tap.
/// - **3× tap:** Immediately opens Stage Mode session controls / exit overlay.
class StageGestureController {
  StageGestureController({
    required this.onShowStatus,
    required this.onOpenControls,
    this.tapWindow = const Duration(milliseconds: 450),
    this.controlsTapCount = 3,
  }) : assert(controlsTapCount >= 3);

  final void Function() onShowStatus;
  final void Function() onOpenControls;
  final Duration tapWindow;
  final int controlsTapCount;

  int _tapCount = 0;
  Timer? _windowTimer;

  int get pendingTapCount => _tapCount;

  /// Records a single confirmed tap (after edge-guard & hold-to-exit filtering).
  void recordTap() {
    _tapCount++;
    _windowTimer?.cancel();

    if (_tapCount >= controlsTapCount) {
      _tapCount = 0;
      onOpenControls();
      return;
    }

    _windowTimer = Timer(tapWindow, _onWindowExpired);
  }

  void _onWindowExpired() {
    final count = _tapCount;
    _tapCount = 0;
    _windowTimer = null;

    if (count == 2) {
      onShowStatus();
    }
    // count == 1 intentionally does nothing.
  }

  /// Clears any in-flight tap sequence without firing callbacks.
  void reset() {
    _tapCount = 0;
    _windowTimer?.cancel();
    _windowTimer = null;
  }

  void dispose() {
    reset();
  }
}
