import 'package:shared_preferences/shared_preferences.dart';

/// Per-session counter for interleaved A/B blocks.
///
/// **This file ships before the mechanism it will drive, and that order is the
/// point.** Once an A/B arm is chosen locally instead of read from
/// `dsp_version_config`, the row stops being the truth about what the app ran —
/// so the channel that records the arm has to exist, and be verified, while the
/// two still agree. The evening of 2026-09-18 lost four blocks to the opposite
/// mistake: the design assumed a config flip that never happened, and nothing
/// in the telemetry could have said so except the FNV fingerprint, which is a
/// property of the server's answer rather than of the app's behaviour.
///
/// [n] is the auditable part. It advances once per **visualizer entry**, not
/// once per process: the owner ends a block by leaving the visualizer and
/// starts the next by re-entering, without restarting the app
/// (`VisualizerScreen.initState` re-runs, which is also where the remote config
/// is fetched). A counter tied to process start would freeze across a whole
/// evening of blocks.
///
/// The increment is unconditional — never gated on how long the session lasted
/// or on how it ended. A 48 s aborted block still burns a slot, and that is
/// deliberate: an arm that depends on the outcome is not an arm. The imbalance
/// becomes visible in the logged `n`, and the answer is to play one more block.
///
/// Nothing here selects an arm yet. The A,B,B,A pattern arrives with
/// `ab_split`; until then this only counts and reports.
abstract final class AbSplit {
  static const _prefsKey = 'ab_split_session_n_v1';

  static int _n = 0;
  static Future<void> _ready = Future<void>.value();

  /// Pattern index of the current session. 0 before the first
  /// [beginSession] completes, which is also what a device with unreadable
  /// prefs reports for every session — see [beginSession].
  static int get n => _n;

  /// Completes once [n] holds this session's value. The remote-config logger
  /// awaits this so `n` can never be written one session behind.
  static Future<void> get ready => _ready;

  /// Advance to the next session. Called from `VisualizerScreen.initState`,
  /// once per entry.
  ///
  /// A failed read leaves [n] at its previous value rather than resetting to 0:
  /// a counter that silently restarts would hand out the same arm twice and the
  /// balance check would still read as satisfied. Prefs failures are rare and
  /// this cannot crash a session start, so it is caught and carried.
  static Future<void> beginSession() {
    return _ready = () async {
      try {
        final prefs = await SharedPreferences.getInstance();
        _n = (prefs.getInt(_prefsKey) ?? 0) + 1;
        await prefs.setInt(_prefsKey, _n);
      } catch (_) {
        // Keep the last value; see the doc comment above.
      }
    }();
  }

  /// Reset the counter. Test seam only — nothing in the app calls this, because
  /// a counter the app can reset is a counter that can silently rebalance an
  /// evening.
  static Future<void> debugReset() async {
    _n = 0;
    _ready = Future<void>.value();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_prefsKey);
    } catch (_) {}
  }
}
