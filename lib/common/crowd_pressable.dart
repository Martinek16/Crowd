import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

/// Tactile press for tiles and cards (Design System v1.0 §6): scale
/// 1.0 -> 0.965 in 90 ms easeOutCubic on the way down, back on a spring
/// (mass 1, bounce 0.10, ~220 ms) on release. No scale when animations are
/// disabled (the pressed callback still fires); inert when [enabled] is false.
///
/// [onPressedChanged] lets a tile swap its surface (S1 -> S2) while held.
class CrowdPressable extends StatefulWidget {
  const CrowdPressable({
    super.key,
    required this.child,
    this.enabled = true,
    this.onPressedChanged,
  });

  final Widget child;
  final bool enabled;
  final ValueChanged<bool>? onPressedChanged;

  /// Scale while held.
  static const double pressedScale = 0.965;

  static const Duration downDuration = Duration(milliseconds: 90);
  static const Duration upDuration = Duration(milliseconds: 220);

  @override
  State<CrowdPressable> createState() => _CrowdPressableState();
}

class _CrowdPressableState extends State<CrowdPressable>
    with SingleTickerProviderStateMixin {
  // 0 = resting, 1 = fully pressed. Unbounded so the release spring may
  // overshoot slightly past rest.
  late final AnimationController _c;
  bool _pressed = false;

  @override
  void initState() {
    super.initState();
    _c = AnimationController.unbounded(vsync: this);
  }

  void _setPressed(bool value) {
    if (!widget.enabled || _pressed == value) return;
    _pressed = value;
    widget.onPressedChanged?.call(value);
    if (value) {
      _c.animateTo(
        1,
        duration: CrowdPressable.downDuration,
        curve: Curves.easeOutCubic,
      );
    } else {
      _c.animateWith(
        SpringSimulation(
          SpringDescription.withDurationAndBounce(
            duration: CrowdPressable.upDuration,
            bounce: 0.10,
          ),
          _c.value,
          0,
          _c.velocity,
        ),
      );
    }
  }

  @override
  void didUpdateWidget(CrowdPressable old) {
    super.didUpdateWidget(old);
    // Disabled mid-press: let go, or the tile stays stuck pressed. The parent
    // is told after this frame — it may be the widget rebuilding right now.
    if (!widget.enabled && _pressed) {
      _pressed = false;
      _c.value = 0;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onPressedChanged?.call(false);
      });
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    // Reduce motion keeps the pressed surface (S1 -> S2), only the scale goes.
    final animate = !MediaQuery.disableAnimationsOf(context);
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _setPressed(true),
      onPointerUp: (_) => _setPressed(false),
      onPointerCancel: (_) => _setPressed(false),
      child: !animate
          ? widget.child
          : AnimatedBuilder(
              animation: _c,
              builder: (context, child) => Transform.scale(
                scale: 1 - (1 - CrowdPressable.pressedScale) * _c.value,
                child: child,
              ),
              child: widget.child,
            ),
    );
  }
}
