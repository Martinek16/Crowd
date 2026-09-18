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

  /// The block pattern, as the value `se_phase_guard_enabled` takes.
  ///
  /// A,B,B,A — balanced, and interleaved so a drift across the evening falls on
  /// both arms rather than on the second half. The validity check compares the
  /// two A blocks against each other before any A-vs-B statement is made, which
  /// is only possible because the sequence opens and closes on A.
  ///
  /// **The arms are ABSOLUTE: A is the guard on, B is the guard off.** Defining
  /// B as "the inverse of whatever the row says" would make B mean different
  /// things in different weeks and the data would stop pooling across evenings
  /// — the same defect as a field name that carries two quantities, only slower
  /// to surface.
  static const List<double> pattern = <double>[1.0, 0.0, 0.0, 1.0];

  /// Letter for [n], for the overlay. The CURRENT block only: printing the next
  /// one would invite starting a block to get a particular arm.
  static String letterFor(int index) =>
      index <= 0 ? '?' : (pattern[(index - 1) % pattern.length] >= 0.5 ? 'A' : 'B');

  /// What the split does to this session. Telemetry (`abx`).
  static const int stateOff = 0;

  /// `ab_split` is on and this session's arm came from [pattern].
  static const int stateActive = 1;

  /// `ab_split` is on but the row's `se_phase_guard_enabled` is no longer the
  /// A value, so the split did NOT run and the row's value was used.
  ///
  /// The pattern assumes A is the current production default. Once production
  /// has moved, an evening run against this pattern is measuring something
  /// other than what it claims, and proceeding silently is how an experiment
  /// ends up with an arm nobody can name afterwards.
  static const int stateRefusedRowMoved = 2;

  /// Resolve this session's arm.
  ///
  /// Returns the value `se_phase_guard_enabled` should take, and the state to
  /// log. Pure — [rowValue] is what the server sent (null when the row carries
  /// no value), [splitFlag] is `ab_split`.
  static (double? value, int state) resolve({
    required double? splitFlag,
    required double? rowValue,
    required int index,
  }) {
    if (splitFlag == null || splitFlag < 0.5) return (rowValue, stateOff);
    // A is "guard on". If the row no longer says that, production has moved.
    if (rowValue == null || rowValue < 0.5) {
      return (rowValue, stateRefusedRowMoved);
    }
    if (index <= 0) return (rowValue, stateRefusedRowMoved);
    return (pattern[(index - 1) % pattern.length], stateActive);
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
