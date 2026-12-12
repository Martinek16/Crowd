import 'beat_presence.dart';
import 'swap_hearing_probe.dart';

/// Was a Pulse ring / Flash change HEARD on the beat? Telemetry only — decides
/// nothing (issue-112, 2026-12-12).
///
/// Why: the webapp judges every 10 s window on three viewer checks — On the
/// beat (`hoffr50`, the swap's distance to the nearest REGULAR onset), Even
/// rhythm (`swap_interval_cv`, `sgap`) and Right speed (`sgap` vs BPM). All of
/// them are built from Basic's swap hooks. Pulse and Flash never call those,
/// so a Pulse session (82805145, 2026-12-12) showed "10/10 Excellent" with all
/// three checks "measured in 0 %": nothing was measured, and the score read as
/// perfect.
///
/// This probe gives the other effects the same `hoffr` measurement Basic gets
/// from SwapEffect's private [BeatPresence] + [SwapHearingProbe]: it owns its
/// own pair, fed by the screen once per analyzed frame whatever effect is
/// showing, and resolves every visible event registered with [noteEvent]. The
/// rhythm and speed checks need no new code — the screen routes the same
/// events through `logSwap` / `logSwapPhase` / SwapQualityMonitor.
///
/// Dark launch: `efx_tel_enabled` (default off). Off ⇒ [onFrame] returns an
/// empty list without touching state and [noteEvent] is a no-op. A toggle in
/// either direction clears all evidence. Pure Dart, injected time.
class EffectEventProbe {
  bool _enabled = false;
  final BeatPresence _presence = BeatPresence();
  final SwapHearingProbe _hearing = SwapHearingProbe();

  bool get enabled => _enabled;

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final v = cfg['efx_tel_enabled'];
    if (v is! num) return;
    final on = v >= 0.5;
    if (on != _enabled) reset();
    _enabled = on;
  }

  /// One analyzed frame: [osf] the native onset strength (or the gated OSF
  /// when native has none), [silent] the frame is below the silence floor.
  /// Returns the events resolved on this frame (usually none).
  List<SwapHearing> onFrame({
    required double nowMs,
    required double osf,
    required bool silent,
  }) {
    if (!_enabled || !nowMs.isFinite) return const <SwapHearing>[];
    _presence.onFrame(nowMs: nowMs, osf: osf.isFinite ? osf : 0, silent: silent);
    return _hearing.onFrame(
      nowMs: nowMs,
      onset: _presence.onsetEdge,
      regular: _presence.regularEdge,
    );
  }

  /// Register one visible event fired at [nowMs], meant for the beat [leadMs]
  /// later (the anticipator lead; 0 for a reactive edge). Same convention as
  /// SwapEffect's `noteSwap(beatMs: now + fireLead)`.
  void noteEvent({
    required double nowMs,
    required double leadMs,
    required String path,
  }) {
    if (!_enabled) return;
    final lead = leadMs.isFinite ? leadMs.clamp(0.0, 400.0) : 0.0;
    _hearing.noteSwap(beatMs: nowMs + lead, path: path);
  }

  void reset() {
    _presence.reset();
    _hearing.reset();
  }
}
