import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'logger.dart';

/// A single Supabase write that was deferred because the device was offline.
///
/// Stores everything needed to replay the exact PostgREST call later:
/// the table, the operation kind, the JSON payload, and (for upsert/update)
/// the conflict / equality targeting. Serialised to one JSON file per write
/// by [SupabaseOutbox].
enum WriteMode { insert, upsert, update }

class PendingWrite {
  final String table;
  final WriteMode mode;
  final Map<String, dynamic> payload;
  final String? onConflict; // upsert only
  final String? eqColumn;   // update only
  final String? eqValue;    // update only

  /// Stable identity for "the latest write of this kind for this session".
  /// When a new write with the same [dedupKey] is enqueued, the older queued
  /// copy is removed first — so a long offline session that re-flushes its
  /// (idempotent) DSP upsert many times keeps only one file, not hundreds.
  /// Null = never deduped (each enqueue is a distinct row, e.g. inserts).
  final String? dedupKey;

  const PendingWrite({
    required this.table,
    required this.mode,
    required this.payload,
    this.onConflict,
    this.eqColumn,
    this.eqValue,
    this.dedupKey,
  });

  Map<String, dynamic> toJson() => {
        'table': table,
        'mode': mode.name,
        'payload': payload,
        if (onConflict != null) 'onConflict': onConflict,
        if (eqColumn != null) 'eqColumn': eqColumn,
        if (eqValue != null) 'eqValue': eqValue,
        if (dedupKey != null) 'dedupKey': dedupKey,
      };

  factory PendingWrite.fromJson(Map<String, dynamic> j) => PendingWrite(
        table: j['table'] as String,
        mode: WriteMode.values.firstWhere((m) => m.name == j['mode']),
        payload: Map<String, dynamic>.from(j['payload'] as Map),
        onConflict: j['onConflict'] as String?,
        eqColumn: j['eqColumn'] as String?,
        eqValue: j['eqValue'] as String?,
        dedupKey: j['dedupKey'] as String?,
      );
}

/// Disk-backed queue of Supabase writes that failed while offline.
///
/// Each pending write is one JSON file under `<appDocs>/supabase_outbox/`,
/// named `<zero-padded-seq>__<sanitised-dedupKey>.json`. The seq prefix is a
/// monotonic counter (persisted in SharedPreferences) so lexicographic file
/// order == enqueue order == replay order. Because `app_sessions` inserts are
/// always enqueued first (session start) and never superseded, replaying in
/// seq order satisfies the FK chain (parent row before child-table writes).
///
/// [flush] replays oldest-first, deleting each file on success. On a network
/// error it stops and keeps the remainder for the next launch (preserving
/// order). On a permanent error (schema / constraint — server was reachable)
/// it drops the file so one bad write can never wedge the queue forever.
abstract final class SupabaseOutbox {
  static const _dirName = 'supabase_outbox';
  static const _seqKey = 'supabase_outbox_seq';

  /// Hard ceiling on queued files. Keeps disk bounded if the device stays
  /// offline across many sessions; oldest files are dropped past this.
  static const _maxFiles = 200;

  /// Test seam — overrides the storage directory so the queue can be exercised
  /// without a platform path_provider channel.
  @visibleForTesting
  static Directory? debugDirOverride;

  /// Test seam — overrides the external storage directory when [keepLocal] is
  /// enabled so internal vs. USB-accessible queue switching can be tested.
  @visibleForTesting
  static Directory? debugExternalDirOverride;

  /// When true on Android (armed via `outbox_keep_local=1` in `probe_on`),
  /// the active queue lives under external storage (`/sdcard/Android/data/
  /// com.crowd.lightshow/files/supabase_outbox/`) so `adb` can pull and replay
  /// offline writes from release builds without `run-as`.
  static bool keepLocal = false;

  static void applyConfig(Map<String, dynamic> cfg) {
    final v = cfg['outbox_keep_local'];
    if (v is num) {
      keepLocal = v >= 0.5;
    } else if (v is bool) {
      keepLocal = v;
    }
  }

  static Future<bool> _probeEnablesExternalOutbox(Directory ext) async {
    try {
      final marker = File('${ext.path}/probe_on');
      if (!await marker.exists()) return false;
      for (final line in await marker.readAsLines()) {
        final i = line.indexOf('=');
        if (i <= 0) continue;
        if (line.substring(0, i).trim() != 'outbox_keep_local') continue;
        final v = double.tryParse(line.substring(i + 1).trim());
        if (v != null && v >= 0.5) return true;
      }
    } catch (_) {}
    return false;
  }

  static Future<Directory> _dir() async {
    Directory? androidExt;
    if (!keepLocal &&
        debugDirOverride == null &&
        debugExternalDirOverride == null &&
        Platform.isAndroid) {
      androidExt = await getExternalStorageDirectory();
      if (androidExt != null && await _probeEnablesExternalOutbox(androidExt)) {
        keepLocal = true;
      }
    }
    if (keepLocal) {
      if (debugExternalDirOverride != null) {
        if (!await debugExternalDirOverride!.exists()) {
          await debugExternalDirOverride!.create(recursive: true);
        }
        return debugExternalDirOverride!;
      }
      if (Platform.isAndroid) {
        androidExt ??= await getExternalStorageDirectory();
        if (androidExt != null) {
          final extDir = Directory('${androidExt.path}/$_dirName');
          if (!await extDir.exists()) await extDir.create(recursive: true);
          return extDir;
        }
      }
    }
    if (debugDirOverride != null) {
      if (!await debugDirOverride!.exists()) {
        await debugDirOverride!.create(recursive: true);
      }
      return debugDirOverride!;
    }
    final base = await getApplicationDocumentsDirectory();
    final d = Directory('${base.path}/$_dirName');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  static Future<int> _nextSeq() async {
    final prefs = await SharedPreferences.getInstance();
    final n = (prefs.getInt(_seqKey) ?? 0) + 1;
    await prefs.setInt(_seqKey, n);
    return n;
  }

  static String _sanitise(String s) =>
      s.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '-');

  /// Persist [w] to disk for later replay. Best-effort: a disk failure is
  /// swallowed (telemetry must never affect the user), the data is simply lost.
  static Future<void> enqueue(PendingWrite w) async {
    try {
      final dir = await _dir();

      // Drop any older queued write with the same identity so repeated
      // idempotent upserts don't pile up.
      if (w.dedupKey != null) {
        final suffix = '__${_sanitise(w.dedupKey!)}.json';
        await for (final f in dir.list()) {
          if (f is File && f.path.endsWith(suffix)) {
            try {
              await f.delete();
            } catch (_) {/* ignore */}
          }
        }
      }

      final seq = await _nextSeq();
      final tag = w.dedupKey != null ? _sanitise(w.dedupKey!) : 'x';
      final name = '${seq.toString().padLeft(12, '0')}__$tag.json';
      await File('${dir.path}/$name').writeAsString(jsonEncode(w.toJson()));
      await _enforceCap(dir);
      AppLogger.i('Outbox', 'queued ${w.table}/${w.mode.name} (seq $seq)');
    } catch (e) {
      AppLogger.w('Outbox', 'enqueue failed: $e');
    }
  }

  static Future<void> _enforceCap(Directory dir) async {
    final files = await _sortedFiles(dir);
    if (files.length <= _maxFiles) return;
    for (final f in files.take(files.length - _maxFiles)) {
      try {
        await f.delete();
      } catch (_) {/* ignore */}
    }
  }

  static Future<List<File>> _sortedFiles(Directory dir) async {
    final files = <File>[];
    await for (final f in dir.list()) {
      if (f is File && f.path.endsWith('.json')) files.add(f);
    }
    // Zero-padded seq prefix → lexicographic order matches numeric order.
    files.sort((a, b) => a.path.compareTo(b.path));
    return files;
  }

  /// True if there is at least one queued write waiting to upload.
  static Future<bool> hasPending() async {
    try {
      final dir = await _dir();
      return (await _sortedFiles(dir)).isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  /// Delete all queued offline telemetry files across both internal and
  /// external outbox directories (used on opt-out and GDPR data deletion).
  static Future<void> clear() async {
    final dirs = <Directory>[];
    if (debugDirOverride != null) {
      dirs.add(debugDirOverride!);
      if (debugExternalDirOverride != null) {
        dirs.add(debugExternalDirOverride!);
      }
    } else {
      try {
        final base = await getApplicationDocumentsDirectory();
        dirs.add(Directory('${base.path}/$_dirName'));
      } catch (_) {}
      if (Platform.isAndroid) {
        try {
          final ext = await getExternalStorageDirectory();
          if (ext != null) dirs.add(Directory('${ext.path}/$_dirName'));
        } catch (_) {}
      }
    }
    final seen = <String>{};
    for (final dir in dirs) {
      if (!seen.add(dir.path)) continue;
      try {
        if (!dir.existsSync()) continue;
        for (final f in dir.listSync()) {
          if (f is File && f.path.endsWith('.json')) {
            try {
              f.deleteSync();
            } catch (_) {/* ignore */}
          }
        }
      } catch (_) {/* ignore */}
    }
  }

  static bool _flushing = false;

  /// Replay all queued writes oldest-first via [exec].
  ///
  /// [isNetworkError] classifies a thrown error: true = still offline (stop,
  /// keep the rest for next time); false = permanent (drop the file). Corrupt
  /// files are dropped. Safe to call repeatedly; a no-op when the queue is empty.
  static Future<void> flush(
    Future<void> Function(PendingWrite write) exec,
    bool Function(Object error) isNetworkError,
  ) async {
    if (_flushing) return;
    _flushing = true;
    try {
      Directory dir;
      try {
        dir = await _dir();
      } catch (_) {
        return;
      }
      final files = await _sortedFiles(dir);
      if (files.isEmpty) return;

      var sent = 0;
      for (final f in files) {
        PendingWrite w;
        try {
          w = PendingWrite.fromJson(
              jsonDecode(await f.readAsString()) as Map<String, dynamic>);
        } catch (_) {
          // Unreadable / corrupt — discard so it can't block the queue.
          try {
            await f.delete();
          } catch (_) {/* ignore */}
          continue;
        }
        try {
          await exec(w);
          try {
            await f.delete();
          } catch (_) {/* ignore */}
          sent++;
        } catch (e) {
          if (isNetworkError(e)) {
            // Still offline. Stop now and keep this file + all later ones so
            // ordering (and the FK chain) is preserved for the next attempt.
            if (sent > 0) {
              AppLogger.i('Outbox', 'flushed $sent, still offline — paused');
            }
            return;
          }
          // Server reachable but the write is permanently rejected (e.g. schema
          // drift / constraint). Drop it so it never wedges the queue.
          AppLogger.w('Outbox',
              'dropping ${w.table}/${w.mode.name} — permanent error: $e');
          try {
            await f.delete();
          } catch (_) {/* ignore */}
        }
      }
      if (sent > 0) AppLogger.i('Outbox', 'flushed $sent queued write(s)');
    } finally {
      _flushing = false;
    }
  }
}
