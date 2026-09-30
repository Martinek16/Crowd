import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'logger.dart';

/// Stores a session's [ShowLog] rows losslessly and hands them to an uploader.
///
/// Rows collect in memory from the first frame. [flush] gzips what has
/// collected into `<root>/<sessionId>/part_NNNN.jsonl.gz` — only when [keep]
/// says so (the `showlog_enabled` flag, which arrives with the config ~0.7 s
/// after capture starts, so the first second is never lost) — and then tries
/// to upload every part still on disk, of this session and of any earlier one.
/// A part is deleted only after its upload succeeded, so a crash, a lost
/// network or a killed app costs nothing: the next session sends it.
///
/// No cap: the replaced beat-event buffer stopped at 7200 entries; this one
/// only ever holds the rows since the last flush (~2 min, ~170 KB), and the
/// parts on disk are ~10× smaller once gzipped.
class ShowLogRecorder {
  ShowLogRecorder({
    required this.root,
    required this.sessionId,
    required this.upload,
  });

  /// e.g. `<application support>/show_logs`.
  final Directory root;
  final String sessionId;

  /// Sends one part; `name` is `<sessionId>/part_NNNN.jsonl.gz`. True = stored
  /// remotely (including "already there"), so the local copy may go.
  final Future<bool> Function(String name, Uint8List gz) upload;

  final StringBuffer _buf = StringBuffer();
  int _rows = 0;
  int _part = 0;
  int _rowsTotal = 0;

  int get rowsTotal => _rowsTotal;
  int get parts => _part;

  /// The [ShowLog] sink.
  void add(String line) {
    _buf
      ..write(line)
      ..write('\n');
    _rows++;
    _rowsTotal++;
  }

  /// Writes the collected rows as the next part (if [keep]) and uploads what
  /// is pending. With [keep] false the rows are dropped — the flag is off.
  Future<void> flush({required bool keep}) async {
    if (_rows > 0) {
      final text = _buf.toString();
      _buf.clear();
      _rows = 0;
      if (keep) {
        try {
          final dir = Directory('${root.path}/$sessionId');
          await dir.create(recursive: true);
          final name = 'part_${_part.toString().padLeft(4, '0')}.jsonl.gz';
          await File('${dir.path}/$name')
              .writeAsBytes(gzip.encode(utf8.encode(text)), flush: true);
          _part++;
        } catch (e) {
          AppLogger.w('ShowLog', 'part write failed: $e');
        }
      }
    }
    await uploadPending(root, upload);
  }

  static bool _sweeping = false;

  /// Uploads every part under [root], oldest session first, and deletes each
  /// one that the server accepted. Safe to call at any time; one sweep at once.
  static Future<void> uploadPending(
    Directory root,
    Future<bool> Function(String name, Uint8List gz) upload,
  ) async {
    if (_sweeping || !await root.exists()) return;
    _sweeping = true;
    try {
      final sessions = (await root.list().toList()).whereType<Directory>().toList()
        ..sort((a, b) => a.path.compareTo(b.path));
      for (final s in sessions) {
        final parts = (await s.list().toList()).whereType<File>().toList()
          ..sort((a, b) => a.path.compareTo(b.path));
        for (final p in parts) {
          final name = '${s.uri.pathSegments.where((x) => x.isNotEmpty).last}/'
              '${p.uri.pathSegments.last}';
          bool ok;
          try {
            ok = await upload(name, await p.readAsBytes());
          } catch (e) {
            ok = false;
            AppLogger.w('ShowLog', 'upload $name failed: $e');
          }
          if (!ok) return; // offline: keep everything, try on the next flush
          await p.delete();
        }
        if ((await s.list().toList()).isEmpty) await s.delete();
      }
    } finally {
      _sweeping = false;
    }
  }
}
