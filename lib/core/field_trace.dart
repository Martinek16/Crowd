import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'logger.dart';

/// Field trace (2026-09-26): records every native `features` frame of a live
/// session in the exact line format of a golden trace, so
/// `tools/replay_show.dart` can replay a real session offline with any
/// config arm. Without it, a field problem (session d5b04e8a: which layer
/// produced a doubled tempo) can only be guessed from 10 s beat_sample means.
///
/// ARMED BY A FILE, like the beat probe: `adb shell touch
/// /sdcard/Android/data/com.crowd.lightshow/files/trace_on`. On iOS: a
/// `trace_on` folder in the app's Documents (Files app or the Windows Apple
/// Devices app, issue-121). A user device never has it. Output: `trace_<n>.jsonl` in the same directory, rotated at
/// [maxBytes]; only the newest [keepFiles] are kept, so a long session cannot
/// fill the phone. Pull + replay: `tools/run_field_trace.sh`.
class FieldTrace {
  FieldTrace._();
  static final FieldTrace instance = FieldTrace._();

  static const _marker = 'trace_on';
  static const int maxBytes = 12 * 1024 * 1024;
  // 12 MB ≈ 7 min of frames; 10 files ≈ 70 min. 4 lost the first 28 min
  // of a 39-min session on 2026-09-26 (1de7e096 21:40–29:10).
  static const int keepFiles = 10;
  static const int _flushEvery = 200;

  bool _checked = false;
  bool _armed = false;
  Directory? _dir;
  IOSink? _sink;
  int _index = 0;
  int _bytes = 0;
  int _pending = 0;

  bool get armed => _armed;

  /// True when `trace_on` exists in [dirPath] as a file OR a folder. A folder
  /// counts because the iPhone Files app can create one (On My iPhone > Crowd >
  /// New Folder) but not an empty file, so the owner can arm a trace on the
  /// phone itself (issue-121; `UIFileSharingEnabled` in Info.plist).
  static bool markerPresent(String dirPath) =>
      FileSystemEntity.typeSync('$dirPath/$_marker') !=
      FileSystemEntityType.notFound;

  void _armOnce() {
    if (_checked) return;
    _checked = true;
    unawaited(() async {
      try {
        final dir = Platform.isAndroid
            ? await getExternalStorageDirectory()
            : await getApplicationDocumentsDirectory();
        if (dir == null) return;
        if (!markerPresent(dir.path)) return;
        _dir = dir;
        // Continue after the highest existing index; never overwrite.
        for (final f in dir.listSync().whereType<File>()) {
          final m = RegExp(r'trace_(\d+)\.jsonl$').firstMatch(f.path);
          if (m != null) {
            final i = int.parse(m.group(1)!);
            if (i >= _index) _index = i + 1;
          }
        }
        _open();
        _armed = true;
        AppLogger.w('FieldTrace', 'ARMED — ${dir.path}/trace_$_index.jsonl');
      } catch (e) {
        AppLogger.w('FieldTrace', 'arm failed: $e');
      }
    }());
  }

  void _open() {
    final dir = _dir;
    if (dir == null) return;
    _sink = File('${dir.path}/trace_$_index.jsonl')
        .openWrite(mode: FileMode.writeOnlyAppend);
    _bytes = 0;
    final old = File('${dir.path}/trace_${_index - keepFiles}.jsonl');
    if (old.existsSync()) old.deleteSync();
  }

  /// Call with every raw native `features` map, before parsing.
  void onFeatures(Map<dynamic, dynamic> map) {
    _armOnce();
    if (!_armed) return;
    try {
      final line = jsonEncode(map.map((k, v) => MapEntry('$k', v)));
      _sink?.writeln(line);
      _bytes += line.length + 1;
      if (++_pending >= _flushEvery) {
        _pending = 0;
        unawaited(_sink?.flush());
      }
      if (_bytes >= maxBytes) {
        unawaited(_sink?.close());
        _index++;
        _open();
      }
    } catch (e) {
      AppLogger.w('FieldTrace', 'write failed: $e');
      _armed = false;
    }
  }
}
