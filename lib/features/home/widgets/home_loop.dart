import 'package:flutter/widgets.dart';

import '../../../core/app_health_diagnostics.dart';

/// One shared clock for Home's ambient motion (backdrop and the Start card).
///
/// Stands still under Reduce motion and while the app reports jank, which it
/// re-checks once a second. Everything drawn from [seconds] must use whole
/// cycles per [period], so the wrap is invisible.
mixin HomeLoop<T extends StatefulWidget>
    on State<T>, SingleTickerProviderStateMixin<T> {
  static const int period = 60;

  late final AnimationController loop;
  int _lastJankCheckMs = 0;

  double get seconds => loop.value * period;

  @override
  void initState() {
    super.initState();
    loop = AnimationController(
      vsync: this,
      duration: const Duration(seconds: period),
    )..addListener(_checkJank);
  }

  @override
  void dispose() {
    loop.dispose();
    super.dispose();
  }

  /// Call from `build`: starts or stops the clock to match the settings.
  void syncLoop() {
    final jank = AppHealthDiagnostics.instance.shouldPauseHomeAnimation;
    if (jank) AppHealthDiagnostics.instance.animPausedForJank = true;
    final still = jank || MediaQuery.disableAnimationsOf(context);
    if (still && loop.isAnimating) {
      loop.stop();
    } else if (!still && !loop.isAnimating) {
      loop.repeat();
    }
  }

  void _checkJank() {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (nowMs - _lastJankCheckMs < 1000) return;
    _lastJankCheckMs = nowMs;
    if (!AppHealthDiagnostics.instance.shouldPauseHomeAnimation) return;
    AppHealthDiagnostics.instance.animPausedForJank = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && loop.isAnimating) loop.stop();
    });
  }
}
