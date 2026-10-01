import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/audio/audio_reactive_controller.dart';
import 'package:flutter_test/flutter_test.dart';

/// issue-3 / SPEC R7: the same audio and config must give the same show, also
/// for the second show in one app process.
///
/// The controller lives for the whole process, so its analyzer carried the
/// previous show's config and learned state into the next show until that
/// show's row arrived (~0.7 s in the app, later on a slow network). These tests
/// play the same "show" twice through one controller, the way the app does:
/// the row is applied some time after the show starts.

const _frameMs = 21;
const _rowAtMs = 6000; // the config row arrives after the show has started
const _showMs = 12000;
const _kickMs = 375; // 160 BPM

/// Applied when "the row arrives". A 150 BPM ceiling folds the 160 BPM track to
/// ~79 (measured: 158.9 before the row, 79.2 after), so whether a show starts on
/// the row or on the compiled 192 ceiling is visible in the output.
const _row = <String, dynamic>{
  'show_fresh_analyzer': 1,
  'bpm_range_max': 150.0,
};

AudioFeatures _frame(int tMs, bool kick) => AudioFeatures(
      env: kick ? 0.8 : 0.2,
      onset: kick ? 0.95 : 0.05,
      bands: const <double>[0.30, 0.25, 0.20, 0.10, 0.05, 0.02],
      rms: kick ? 0.4 : 0.1,
      peak: kick ? 0.8 : 0.2,
      timestamp: tMs,
      spectralCentroid: 0.4,
      nativeOsf: kick ? 0.95 : 0.05,
      nativeIsBeat: false,
    );

/// One show at 160 BPM, the row applied at [_rowAtMs].
/// Returns the published bpm and beat flag per frame.
List<String> _playShow(AudioReactiveController c, Map<String, dynamic> row) {
  final out = <String>[];
  var nextKick = 0;
  for (var t = 0; t < _showMs; t += _frameMs) {
    if (t == (_rowAtMs ~/ _frameMs) * _frameMs) c.analyzer.applyRemoteConfig(row);
    final kick = t >= nextKick;
    if (kick) nextKick += _kickMs;
    final a = c.analyzer.analyze(_frame(t, kick));
    out.add('${a.bpm.toStringAsFixed(3)}/${a.isBeat}');
  }
  return out;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AudioReactiveController c;
  setUp(() => c = AudioReactiveController());
  tearDown(() => c.dispose());

  test('the row changes the show (the scenario has teeth)', () {
    final show = _playShow(c, _row);
    final before = show[(_rowAtMs ~/ _frameMs) - 1];
    final atEnd = show.last;
    expect(before, isNot(equals(atEnd)),
        reason: 'the 150 BPM ceiling must move a 160 BPM track after the row');
  });

  test('with show_fresh_analyzer the second show equals the first', () {
    final show1 = _playShow(c, _row);
    final old = c.analyzer;
    expect(c.beginShow(), isTrue);
    expect(identical(c.analyzer, old), isFalse);
    final show2 = _playShow(c, _row);
    expect(show2, show1);
    // Equal is not enough: both could start on a leaked row (a static would
    // survive any analyzer). Before its own row, show 2 must run on the
    // compiled 192 ceiling, i.e. read the 160 BPM track above the row's 150.
    final preRow = double.parse(show2[(_rowAtMs ~/ _frameMs) - 1].split('/').first);
    expect(preRow, greaterThan(150.0));
  });

  test('a third show is also identical (the flag survives into each new row)', () {
    final show1 = _playShow(c, _row);
    c.beginShow();
    _playShow(c, _row);
    expect(c.beginShow(), isTrue);
    expect(_playShow(c, _row), show1);
  });

  test('flag off: beginShow keeps the analyzer (old behaviour, kill switch)', () {
    const rowOff = <String, dynamic>{
      'show_fresh_analyzer': 0,
      'bpm_range_max': 150.0,
    };
    final show1 = _playShow(c, rowOff);
    final old = c.analyzer;
    expect(c.beginShow(), isFalse);
    expect(identical(c.analyzer, old), isTrue);
    // The leak this issue is about: show 2 starts on show 1's row.
    expect(_playShow(c, rowOff), isNot(equals(show1)));
  });

  test('flag absent (Dart default) is off', () {
    expect(AudioAnalyzer().freshPerShow, isFalse);
    expect(c.beginShow(), isFalse);
  });

  test('a new analyzer starts with the flag off until its own row arrives', () {
    c.analyzer.applyRemoteConfig(_row);
    c.beginShow();
    expect(c.analyzer.freshPerShow, isFalse);
    // No row in this show (offline): the next show keeps this analyzer, which
    // carries no config — only the old behaviour, never a crash or a gap.
    expect(c.beginShow(), isFalse);
  });

  test('a mid-show restart (resume, audio watchdog) keeps the show config', () {
    // stop() resets the analyzer and the app does not re-fetch the row on
    // resume, so the range must survive reset() and no new analyzer is made.
    final show = _playShow(c, _row);
    final same = c.analyzer;
    c.analyzer.reset();
    expect(identical(c.analyzer, same), isTrue);
    expect(c.analyzer.freshPerShow, isTrue);
    // Replaying without re-applying the row: still under the 150 ceiling.
    var nextKick = 0;
    var bpm = 0.0;
    for (var t = 0; t < _showMs; t += _frameMs) {
      final kick = t >= nextKick;
      if (kick) nextKick += _kickMs;
      bpm = c.analyzer.analyze(_frame(t, kick)).bpm;
    }
    expect(bpm.toStringAsFixed(3), show.last.split('/').first);
  });
}
