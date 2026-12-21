import 'package:flutter/material.dart';
import 'crowd_tokens.dart';

/// Applies a crisp `0.965` (90 ms) tactile press scale on interactive cards
/// and tiles, automatically bypassed when accessibility animations are disabled
/// or [enabled] is false. Cancels cleanly when a drag/swipe begins.
class CrowdPressable extends StatefulWidget {
  const CrowdPressable({
    super.key,
    required this.child,
    this.enabled = true,
  });

  final Widget child;
  final bool enabled;

  @override
  State<CrowdPressable> createState() => _CrowdPressableState();
}

class _CrowdPressableState extends State<CrowdPressable> {
  bool _pressed = false;
  Offset? _downPosition;

  @override
  void didUpdateWidget(covariant CrowdPressable oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled && _pressed) {
      _pressed = false;
      _downPosition = null;
    }
  }

  void _setPressed(bool value) {
    if (!widget.enabled || _pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled || MediaQuery.disableAnimationsOf(context)) {
      return widget.child;
    }
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (e) {
        _downPosition = e.position;
        _setPressed(true);
      },
      onPointerMove: (e) {
        if (!_pressed || _downPosition == null) return;
        if ((e.position - _downPosition!).distanceSquared > 64.0) {
          _downPosition = null;
          _setPressed(false);
        }
      },
      onPointerUp: (_) {
        _downPosition = null;
        _setPressed(false);
      },
      onPointerCancel: (_) {
        _downPosition = null;
        _setPressed(false);
      },
      child: AnimatedScale(
        scale: _pressed ? 0.965 : 1.0,
        duration: _pressed
            ? CrowdTokens.press
            : const Duration(milliseconds: 180),
        curve: _pressed ? Curves.easeOut : Curves.easeOutCubic,
        child: widget.child,
      ),
    );
  }
}
