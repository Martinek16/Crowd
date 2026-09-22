import 'dart:async';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../audio/audio_analyzer.dart';
import 'logger.dart';

/// Debug-only probe: writes the times of every colour swap and every kick the
/// phone actually HEARS, so the two can be compared without a second device.
///
/// WHY IT EXISTS. Every existing swap-timing metric (`sphase`, `goff`,
/// `swap_bar`) measures the swap against the GRID. If the grid itself sits on
/// the wrong half of the beat, all of them look perfect while the light show is
/// visibly off. This probe measures the swap against the AUDIO instead, which
/// is the only reference the owner's eyes use.
///
/// ARMED BY A FILE, NOT BY A FLAG — the same mechanism the native golden trace
/// uses (AudioReactivePlugin.kt:259). The marker lives in the app's own
/// external files directory, which only adb and the app can write, so a user
/// device never has one and there is nothing to leave switched on by accident:
///
///   adb shell touch /sdcard/Android/data/com.crowd.lightshow/files/probe_on
///   (run the show)
///   adb pull /sdcard/Android/data/com.crowd.lightshow/files/probe_out.jsonl
///
/// The kick detector here is deliberately NOT the DSP's: it is the half-wave
/// rise of bands 0+1, the rawest "a kick just hit" evidence available, so the
/// measurement does not inherit the pipeline's own phase opinion.
class BeatProbe {
  BeatProbe._();
  static final BeatProbe instance = BeatProbe._();

  static const _marker = 'probe_on';
  static const _out = 'probe_out.jsonl';

  /// Rise of bands 0+1 that counts as a kick.
  static const _kickThresh = 0.10;

  /// Shortest gap between two kicks, in ms. 120 ms = 500 BPM ceiling.
  static const _kickRefractoryMs = 120;

  /// Lines buffered before a write. Deliberately small: run_probe.sh ends a
  /// signal with `am force-stop`, so anything still in the buffer is lost. A
  /// 90 s signal produces roughly 400 lines, so a larger threshold could drop
  /// the entire log rather than just its tail.
  static const _flushEvery = 50;

  bool _armed = false;
  bool _checked = false;
  File? _file;
  final _lines = <String>[];

  double _prevBandE = 0.0;
  int _lastKickMs = -1;
  int _lastStatusMs = -1;

  int _frameMs = 0;
  int _cfNative = 0;
  int _cfOnset = 0;
  int _cfTotal = 0;
  int _misses = 0;

  bool get armed => _armed;

  /// Arms the probe against an in-memory sink instead of the device marker
  /// file, for the offline replay (`tools/replay_show.dart`). Same lines, same
  /// order — `analyze_probe.dart` cannot tell the two apart, which is the
  /// point: a golden trace and a microphone run stay directly comparable.
  /// The probe is a singleton and the replay runs many traces in one process,
  /// so the kick detector's carry-over state has to go with the sink.
  void armToSink(void Function(String) sink) {
    _checked = true;
    _armed = true;
    _sink = sink;
    _prevBandE = 0.0;
    _lastKickMs = -1;
    _lastStatusMs = -1;
    _frameMs = 0;
    _cfNative = _cfOnset = _cfTotal = _misses = 0;
  }

  void Function(String)? _sink;

  /// Numeric `key=value` lines inside the [_marker] file, or empty when there
  /// is no marker. The marker is writable by adb and by the app alone, so this
  /// is a device-local config override that costs no database row — the only
  /// way a probe sweep can move one flag across arms while the live config row
  /// stays untouched. An empty marker (`adb shell touch`) yields no keys, so
  /// the normal arming path is unaffected.
  static Future<Map<String, dynamic>> readOverrides() async {
    try {
      final dir = Platform.isAndroid
          ? await getExternalStorageDirectory()
          : await getApplicationDocumentsDirectory();
      if (dir == null) return const {};
      final f = File('${dir.path}/$_marker');
      if (!f.existsSync()) return const {};
      final out = <String, dynamic>{};
      for (final line in await f.readAsLines()) {
        final i = line.indexOf('=');
        if (i <= 0) continue;
        final v = double.tryParse(line.substring(i + 1).trim());
        if (v != null) out[line.substring(0, i).trim()] = v;
      }
      if (out.isNotEmpty) AppLogger.w('BeatProbe', 'config override: $out');
      return out;
    } catch (e) {
      AppLogger.w('BeatProbe', 'override read: $e');
      return const {};
    }
  }

  /// One-shot, fire-and-forget arming check. Safe to call from a hot path: it
  /// returns immediately and the probe stays off until the check completes.
  void _armOnce() {
    if (_checked) return;
    _checked = true;
    unawaited(() async {
      try {
        final dir = Platform.isAndroid
            ? await getExternalStorageDirectory()
            : await getApplicationDocumentsDirectory();
        if (dir == null) return;
        if (!File('${dir.path}/$_marker').existsSync()) return;
        _file = File('${dir.path}/$_out');
        await _file!.writeAsString('');
        _armed = true;
        AppLogger.w('BeatProbe', 'ARMED — writing ${_file!.path}');
      } catch (e) {
        AppLogger.w('BeatProbe', 'arm failed: $e');
      }
    }());
  }

  /// Call once per analyzed frame.
  void onFrame(AnalyzedAudio a, int nowMs) {
    _armOnce();
    if (!_armed) return;
    _frameMs = nowMs;

    final bands = a.raw.bands;
    final e = bands.length >= 2 ? bands[0] + bands[1] : 0.0;
    final rise = e - _prevBandE;
    _prevBandE = e;
    if (rise >= _kickThresh &&
        (_lastKickMs < 0 || nowMs - _lastKickMs >= _kickRefractoryMs)) {
      _lastKickMs = nowMs;
      _add('{"t":$nowMs,"e":"kick","r":${rise.toStringAsFixed(3)}}');
    }

    // Phase source, tempo and clock state once a second — enough to see a
    // source switch or a tempo jump, small enough to stay out of the way.
    if (_lastStatusMs < 0 || nowMs - _lastStatusMs >= 1000) {
      _lastStatusMs = nowMs;
      final src = a.raw.nativeBeatPhase != null ? 'native' : 'dart';
      final st = a.beatClockState == BeatConfidence.locked
          ? 'locked'
          : a.beatClockState == BeatConfidence.drifting
              ? 'drifting'
              : 'searching';
      _add('{"t":$nowMs,"e":"st","src":"$src","bpm":'
          '${a.bpm.toStringAsFixed(1)},"conf":'
          '${a.bpmConfidence.toStringAsFixed(2)},"clk":"$st","ph":'
          '${a.beatPhase.toStringAsFixed(3)},"cfn":$_cfNative,'
          '"cfo":$_cfOnset,"cft":$_cfTotal,"mis":$_misses}');

      // A run ends with `am force-stop` (tools/run_probe.sh), which gives the
      // app no chance to close the file. Writing on this tick as well as at
      // [_flushEvery] bounds what that kill can take to one second of log.
      flush();
    }
  }

  /// Call from the single place a colour swap is committed.
  void onSwap(int nowMs, String path, int stride) {
    if (!_armed) return;
    _add('{"t":$nowMs,"e":"swap","p":"$path","str":$stride}');
  }

  /// Reason a swap was withheld (`_logBlock` tags: rf, abs, rfp, gc, pg, up).
  /// Stamped with the current frame's time — the block sites have no clock of
  /// their own and always run inside a frame.
  void onBlock(String reason) {
    if (!_armed) return;
    _add('{"t":$_frameMs,"e":"blk","r":"$reason"}');
  }

  /// BeatClock confirmation split, pushed once per frame by the owner of the
  /// analyzer. "The clock will not lock" has two causes — no native beat, or
  /// onset strength under the confirm threshold — and only the split says
  /// which branch is dead (beat_clock.dart:668).
  void noteClock(int byNative, int byOnset, int total, int misses) {
    if (!_armed) return;
    _cfNative = byNative;
    _cfOnset = byOnset;
    _cfTotal = total;
    _misses = misses;
  }

  void _add(String line) {
    final s = _sink;
    if (s != null) {
      s(line);
      return;
    }
    _lines.add(line);
    if (_lines.length >= _flushEvery) flush();
  }

  /// Appends what is buffered. Fire-and-forget; ordering is preserved because
  /// the buffer is cleared synchronously before the write is scheduled.
  void flush() {
    final f = _file;
    if (f == null || _lines.isEmpty) return;
    final chunk = '${_lines.join('\n')}\n';
    _lines.clear();
    unawaited(() async {
      try {
        await f.writeAsString(chunk, mode: FileMode.append);
      } catch (e) {
        AppLogger.w('BeatProbe', 'write: $e');
      }
    }());
  }
}
