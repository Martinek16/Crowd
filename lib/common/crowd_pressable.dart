import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'crowd_tokens.dart';

/// Applies a crisp `0.965` (90 ms) tactile press scale on interactive cards
/// and tiles, automatically bypassed when accessibility animations are disabled
/// or [enabled] is false.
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

  @override
  void didUpdateWidget(covariant CrowdPressable oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled && _pressed) {
      _pressed = false;
    }
  }

  void _setPressed(bool value) {
    if (!widget.enabled || _pressed == value) return;
    if (value) {
      HapticFeedback.lightImpact();
    }
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled || MediaQuery.disableAnimationsOf(context)) {
      return widget.child;
    }
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _setPressed(true),
      onPointerUp: (_) => _setPressed(false),
      onPointerCancel: (_) => _setPressed(false),
      child: AnimatedScale(
        scale: _pressed ? 0.965 : 1.0,
        duration: _pressed
            ? CrowdTokens.press
            : const Duration(milliseconds: 220),
        curve: _pressed ? Curves.easeOut : Curves.easeOutBack,
        child: widget.child,
      ),
    );
  }
}
