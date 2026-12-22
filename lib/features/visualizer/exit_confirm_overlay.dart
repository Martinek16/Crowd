import 'dart:async';

import 'package:flutter/material.dart';
import '../../common/crowd_tokens.dart';
import 'visualizer_overlay_theme.dart';

/// "Tap once more to exit", shown over the running show after a triple tap.
///
/// One deliberate tap anywhere confirms; doing nothing dismisses it. A confirm
/// tap has to start after [armDelay], and a burst of taps keeps pushing that
/// back (so it never runs straight through), be a single finger, short and still, and stay
/// off the screen edges where a gripping hand rests.
class ExitConfirmOverlay extends StatefulWidget {
  const ExitConfirmOverlay({
    super.key,
    required this.title,
    required this.hint,
    required this.onExit,
    required this.onDismiss,
    this.edgeWidth = 0,
  });

  final String title;
  final String hint;
  final VoidCallback onExit;
  final VoidCallback onDismiss;
  final double edgeWidth;

  static const Duration armDelay = Duration(milliseconds: 600);
  /// Quiet time needed after a too-early tap. Shorter than [armDelay], so an
  /// impatient but deliberate tapper still gets out.
  static const Duration rearmDelay = Duration(milliseconds: 350);
  static const Duration timeout = Duration(seconds: 4);
  static const Duration maxTap = Duration(milliseconds: 350);
  static const double maxMove = 22;

  @override
  State<ExitConfirmOverlay> createState() => _ExitConfirmOverlayState();
}

class _ExitConfirmOverlayState extends State<ExitConfirmOverlay> {
  Timer? _armTimer;
  Timer? _timeoutTimer;
  Timer? _holdTimer;
  bool _armed = false;
  final Set<int> _down = <int>{};
  int? _candidate;
  Offset _start = Offset.zero;

  @override
  void initState() {
    super.initState();
    _startArming(ExitConfirmOverlay.armDelay);
    _timeoutTimer = Timer(ExitConfirmOverlay.timeout, () {
      // A finger still down must not exit after the message is gone.
      _dropCandidate();
      widget.onDismiss();
    });
  }

  void _startArming(Duration delay) {
    _armed = false;
    _armTimer?.cancel();
    _armTimer = Timer(delay, () => _armed = true);
  }

  void _dropCandidate() {
    _candidate = null;
    _holdTimer?.cancel();
    _holdTimer = null;
  }

  void _onDown(PointerDownEvent e) {
    _down.add(e.pointer);
    final size = MediaQuery.sizeOf(context);
    final p = e.position;
    final w = widget.edgeWidth;
    final onEdge =
        p.dx < w || p.dy < w || p.dx > size.width - w || p.dy > size.height - w;
    if (_down.length > 1 || onEdge) {
      _dropCandidate();
      return;
    }
    if (!_armed) {
      _startArming(ExitConfirmOverlay.rearmDelay);
      return;
    }
    _candidate = e.pointer;
    _start = p;
    _holdTimer = Timer(ExitConfirmOverlay.maxTap, _dropCandidate);
  }

  void _onMove(PointerMoveEvent e) {
    if (e.pointer == _candidate &&
        (e.position - _start).distance >= ExitConfirmOverlay.maxMove) {
      _dropCandidate();
    }
  }

  void _onUp(PointerUpEvent e) {
    _down.remove(e.pointer);
    if (!mounted || e.pointer != _candidate) return;
    _dropCandidate();
    widget.onExit();
  }

  void _onCancel(PointerCancelEvent e) {
    _down.remove(e.pointer);
    if (e.pointer == _candidate) _dropCandidate();
  }

  @override
  void dispose() {
    _armTimer?.cancel();
    _timeoutTimer?.cancel();
    _holdTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      liveRegion: true,
      button: true,
      onTap: widget.onExit,
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: _onDown,
        onPointerMove: _onMove,
        onPointerUp: _onUp,
        onPointerCancel: _onCancel,
        child: ColoredBox(
          color: VisualizerOverlayTheme.backdrop,
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(CrowdTokens.s24),
              child: Center(
                // Large system text shrinks to fit instead of scrolling.
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 320),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          widget.title,
                          textAlign: TextAlign.center,
                          style: CrowdTokens.pageTitle.copyWith(
                            color: VisualizerOverlayTheme.text,
                          ),
                        ),
                        const SizedBox(height: CrowdTokens.s12),
                        Text(
                          widget.hint,
                          textAlign: TextAlign.center,
                          style: CrowdTokens.intro.copyWith(
                            color: VisualizerOverlayTheme.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
