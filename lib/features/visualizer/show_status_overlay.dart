import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../../common/crowd_tokens.dart';
import '../../l10n/app_localizations.dart';
import '../group_mode/connection_plan.dart';
import 'visualizer_overlay_theme.dart';

/// Why the flashlight cannot light in Flash.
enum NoLight { tooWarm, noFlashlight }

/// What the overlay shows. A null field hides its row.
@immutable
class ShowStatus {
  const ShowStatus({this.mic, this.guests, this.link, this.noLight});

  /// How well this phone hears the music, 0..3 bars (null on a guest).
  final int? mic;

  /// Connected phones (host only).
  final int? guests;

  /// Group link (host and guest; null when alone).
  final LinkTier? link;

  /// Flash only: set while the screen is black and the light cannot come on.
  final NoLight? noLight;
}

/// Status over the running show, opened by a double tap: microphone, group,
/// and how to leave.
///
/// Three quick taps end the show; doing nothing closes the overlay. A tap
/// counts only after [armDelay] (a burst that opened the overlay keeps pushing
/// that back), with a single finger, short, still, and off the screen edges
/// where a gripping hand rests.
class ShowStatusOverlay extends StatefulWidget {
  const ShowStatusOverlay({
    super.key,
    required this.read,
    required this.onExit,
    required this.onDismiss,
    this.edgeWidth = 0,
  });

  /// Polled every [refresh] while the overlay is open, never otherwise.
  final ShowStatus Function() read;
  final VoidCallback onExit;
  final VoidCallback onDismiss;
  final double edgeWidth;

  static const int exitTaps = 3;
  static const Duration armDelay = Duration(milliseconds: 600);

  /// Quiet time needed after a too-early tap. Longer than [tapGap], so no
  /// steady burst can ever add up to an exit.
  static const Duration rearmDelay = Duration(milliseconds: 500);

  /// Longest gap between two of the exit taps.
  static const Duration tapGap = Duration(milliseconds: 450);
  static const Duration timeout = Duration(seconds: 5);
  static const Duration maxTap = Duration(milliseconds: 350);
  static const Duration refresh = Duration(milliseconds: 500);
  static const double maxMove = 22;

  @override
  State<ShowStatusOverlay> createState() => _ShowStatusOverlayState();
}

class _ShowStatusOverlayState extends State<ShowStatusOverlay> {
  Timer? _armTimer;
  Timer? _timeoutTimer;
  Timer? _holdTimer;
  Timer? _gapTimer;
  late final Timer _refreshTimer;
  late ShowStatus _status;
  bool _armed = false;
  int _taps = 0;
  final Set<int> _down = <int>{};
  int? _candidate;
  Offset _start = Offset.zero;

  @override
  void initState() {
    super.initState();
    _status = widget.read();
    _refreshTimer = Timer.periodic(ShowStatusOverlay.refresh, (_) {
      setState(() => _status = widget.read());
    });
    _startArming(ShowStatusOverlay.armDelay);
    _restartTimeout();
  }

  void _restartTimeout() {
    _timeoutTimer?.cancel();
    _timeoutTimer = Timer(ShowStatusOverlay.timeout, () {
      // A finger still down must not count after the overlay is gone.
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
    final size = MediaQuery.sizeOf(context);
    final p = e.position;
    final w = widget.edgeWidth;
    final onEdge =
        p.dx < w || p.dy < w || p.dx > size.width - w || p.dy > size.height - w;
    // A thumb gripping the edge is ignored entirely, so it cannot block the
    // taps that leave.
    if (onEdge) return;
    _down.add(e.pointer);
    if (_down.length > 1) {
      _dropCandidate();
      return;
    }
    if (!_armed) {
      _startArming(ShowStatusOverlay.rearmDelay);
      return;
    }
    _candidate = e.pointer;
    _start = p;
    _holdTimer = Timer(ShowStatusOverlay.maxTap, _dropCandidate);
  }

  void _onMove(PointerMoveEvent e) {
    if (e.pointer == _candidate &&
        (e.position - _start).distance >= ShowStatusOverlay.maxMove) {
      _dropCandidate();
    }
  }

  void _onUp(PointerUpEvent e) {
    _down.remove(e.pointer);
    if (!mounted || e.pointer != _candidate) return;
    _dropCandidate();
    _gapTimer?.cancel();
    if (_taps + 1 >= ShowStatusOverlay.exitTaps) {
      widget.onExit();
      return;
    }
    _taps++;
    _restartTimeout();
    _gapTimer = Timer(ShowStatusOverlay.tapGap, () => _taps = 0);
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
    _gapTimer?.cancel();
    _refreshTimer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final mic = _status.mic;
    final guests = _status.guests;
    final link = _status.link;
    final noLight = _status.noLight;
    final noLightText = switch (noLight) {
      NoLight.tooWarm => l10n.visLightTooWarm,
      NoLight.noFlashlight => l10n.settingsFlashNoHardware,
      null => null,
    };
    // Just below the notch / Dynamic Island, also with the system bars hidden.
    final top = math.max(
      MediaQuery.paddingOf(context).top,
      MediaQuery.viewPaddingOf(context).top,
    );

    final items = <Widget>[
      if (noLight != null)
        Icon(
          Icons.flashlight_off_rounded,
          size: _iconSize,
          color: CrowdTokens.dark.statusWarn,
        ),
      if (mic != null) _StatusItem(icon: Icons.mic_rounded, bars: mic),
      if (guests != null)
        Semantics(
          label: l10n.homeNearbyPhones(guests),
          excludeSemantics: true,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.smartphone_rounded,
                size: _iconSize,
                color: VisualizerOverlayTheme.text,
              ),
              const SizedBox(width: CrowdTokens.s4),
              Text(
                '$guests',
                style: CrowdTokens.body.copyWith(
                  color: VisualizerOverlayTheme.text,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      if (link != null)
        _StatusItem(
          icon: link == LinkTier.offline
              ? Icons.wifi_off_rounded
              : Icons.wifi_rounded,
          bars: switch (link) {
            LinkTier.excellent => 3,
            LinkTier.good => 2,
            LinkTier.poor => 1,
            LinkTier.checking || LinkTier.offline => 0,
          },
          label: switch (link) {
            LinkTier.checking => l10n.netTierChecking,
            LinkTier.excellent => l10n.netTierExcellent,
            LinkTier.good => l10n.netTierGood,
            LinkTier.poor => l10n.netTierPoor,
            LinkTier.offline => l10n.netTierOffline,
          },
        ),
    ];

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
          // Lighter than other overlays: the show stays visible behind it.
          color: CrowdTokens.dark.bg.withValues(alpha: 0.7),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Positioned(
                top: top + CrowdTokens.s12,
                left: CrowdTokens.s16,
                right: CrowdTokens.s16,
                child: Column(
                  children: [
                    // One row, never wraps: large text shrinks to fit.
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (var i = 0; i < items.length; i++) ...[
                            if (i > 0) const SizedBox(width: CrowdTokens.s24),
                            items[i],
                          ],
                        ],
                      ),
                    ),
                    if (noLightText != null) ...[
                      const SizedBox(height: CrowdTokens.s8),
                      Text(
                        noLightText,
                        textAlign: TextAlign.center,
                        style: CrowdTokens.note.copyWith(
                          color: VisualizerOverlayTheme.textMuted,
                        ),
                      ),
                    ],
                    if (mic != null && mic <= 1) ...[
                      const SizedBox(height: CrowdTokens.s8),
                      Text(
                        l10n.audioLockHintWeak,
                        textAlign: TextAlign.center,
                        style: CrowdTokens.note.copyWith(
                          color: VisualizerOverlayTheme.textMuted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              // Centre of the whole screen, one line.
              Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: CrowdTokens.s24,
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.touch_app_rounded,
                          size: 24,
                          color: VisualizerOverlayTheme.text,
                        ),
                        const SizedBox(width: CrowdTokens.s8),
                        Text(
                          l10n.visTapToExit,
                          style: CrowdTokens.body.copyWith(
                            color: VisualizerOverlayTheme.text,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

const double _iconSize = 20;

/// An icon and three small rising bars: green = 3, amber = 2, red = 1.
class _StatusItem extends StatelessWidget {
  const _StatusItem({required this.icon, required this.bars, this.label});

  final IconData icon;
  final int bars;

  /// For screen readers only; the row shows no words.
  final String? label;

  @override
  Widget build(BuildContext context) {
    const d = CrowdTokens.dark;
    final color = switch (bars) {
      3 => d.statusOk,
      2 => d.statusWarn,
      _ => d.statusError,
    };
    return Semantics(
      label: label,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Icon(icon, size: _iconSize, color: VisualizerOverlayTheme.text),
          const SizedBox(width: CrowdTokens.s4),
          for (var i = 0; i < 3; i++)
            Container(
              width: 4,
              height: 7.0 + i * 4,
              margin: const EdgeInsets.only(left: 2, bottom: 3),
              decoration: BoxDecoration(
                color: i < bars ? color : d.onHero.withValues(alpha: 0.20),
                borderRadius: BorderRadius.circular(1),
              ),
            ),
        ],
      ),
    );
  }
}
