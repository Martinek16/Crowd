import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';

/// Accumulates timestamped events during an org-event show run.
///
/// Call [start] when the event opens its lobby (warmup phase).
/// Call log methods throughout the show.
/// Call [finish] to get the compressed snapshot to persist.
///
/// The log is kept in memory only and is never persisted until [finish] is
/// called — no ongoing Supabase writes, no SharedPreferences churn.
class OrgSessionLogger {
  /// Epoch ms when [start] was called.
  int? _startMs;

  /// Ordered list of log entries: {t: ms-since-start, e: event-name, ...extra}
  final List<Map<String, dynamic>> _entries = [];

  // ── Snapshot of settings at session start ────────────────────────────────

  Map<String, dynamic>? _settingsSnapshot;

  // ── Running counters ─────────────────────────────────────────────────────

  int _peakMembers  = 0;
  int _totalJoins   = 0;
  int _beatCount    = 0;
  double _bpmSum    = 0;
  int _bpmSamples   = 0;

  // ── Lifecycle ────────────────────────────────────────────────────────────

  bool get isStarted => _startMs != null;

  void start({Map<String, dynamic>? settingsSnapshot}) {
    _startMs           = DateTime.now().millisecondsSinceEpoch;
    _settingsSnapshot  = settingsSnapshot;
    _entries.clear();
    _peakMembers       = 0;
    _totalJoins        = 0;
    _beatCount         = 0;
    _bpmSum            = 0;
    _bpmSamples        = 0;
    _log({'e': 'session_start'});
  }

  // ── Event log helpers ────────────────────────────────────────────────────

  void logPhaseChange(String phase) => _log({'e': 'phase', 'v': phase});

  void logGuestJoin(int memberCount) {
    _totalJoins++;
    if (memberCount > _peakMembers) _peakMembers = memberCount;
    _log({'e': 'guest_join', 'count': memberCount});
  }

  void logGuestLeave(int memberCount) => _log({'e': 'guest_leave', 'count': memberCount});

  void logPresetApplied(String presetName) => _log({'e': 'preset', 'v': presetName});

  void logEffectChange(String effect, String palette) =>
      _log({'e': 'effect', 'eff': effect, 'pal': palette});

  void logInteractionSent(String type, String id) =>
      _log({'e': 'interaction', 'type': type, 'id': id});

  void logError(String tag, String message) =>
      _log({'e': 'error', 'tag': tag, 'msg': message});

  /// Called ~20 Hz from audio frames — lightweight, only samples occasionally.
  void sampleAudio({required double bpm, required bool isBeat}) {
    if (isBeat) _beatCount++;
    _bpmSum     += bpm;
    _bpmSamples += 1;
  }

  /// Update peak member count directly (called whenever memberCount changes).
  void updateMemberCount(int count) {
    if (count > _peakMembers) _peakMembers = count;
  }

  // ── Finish ───────────────────────────────────────────────────────────────

  /// Returns the final log payload ready to be stored.
  /// [peakMembersOverride] allows passing the authoritative peak from GroupState.
  OrgSessionLogPayload finish({int? peakMembersOverride}) {
    final endMs     = DateTime.now().millisecondsSinceEpoch;
    final durationS = _startMs != null ? ((endMs - _startMs!) / 1000).round() : 0;
    final peak      = (peakMembersOverride ?? _peakMembers).clamp(0, 99999);
    _log({'e': 'session_end', 'duration_s': durationS, 'peak': peak});

    final avgBpm = _bpmSamples > 0 ? _bpmSum / _bpmSamples : 0.0;
    final doc = <String, dynamic>{
      'v':        1,
      'duration_s': durationS,
      'peak':     peak,
      'joins':    _totalJoins,
      'beats':    _beatCount,
      'avg_bpm':  double.parse(avgBpm.toStringAsFixed(1)),
      if (_settingsSnapshot != null) 'settings': _settingsSnapshot,
      'events':   _entries,
    };

    // Compress with gzip → base64 so it fits in JSONB as a string value
    final jsonStr    = jsonEncode(doc);
    final compressed = _gzipBase64(jsonStr);

    return OrgSessionLogPayload(
      peakMembers:  peak,
      totalJoins:   _totalJoins,
      durationS:    durationS,
      logData:      {'compressed': compressed, 'size': jsonStr.length},
    );
  }

  // ── Internals ─────────────────────────────────────────────────────────────

  // Hard cap prevents unbounded growth during very long org sessions.
  // ~500 entries × ~200 bytes each ≈ 100 KB before GZIP compression.
  static const int _maxEntries = 500;

  void _log(Map<String, dynamic> entry) {
    if (_startMs == null) return;
    if (_entries.length >= _maxEntries) return;
    entry['t'] = DateTime.now().millisecondsSinceEpoch - _startMs!;
    _entries.add(entry);
  }

  /// GZIP-compresses [input] and returns a base-64 encoded string.
  /// Falls back to plain base64 if compression is unavailable.
  static String _gzipBase64(String input) {
    try {
      final bytes      = utf8.encode(input);
      final compressed = GZipCodec().encode(bytes);
      return base64Encode(compressed);
    } catch (_) {
      return base64Encode(utf8.encode(input));
    }
  }
}

/// Payload returned by [OrgSessionLogger.finish].
@immutable
class OrgSessionLogPayload {
  final int peakMembers;
  final int totalJoins;
  final int durationS;
  /// JSONB-ready map — contains `compressed` (base64 gzip) + `size` (raw bytes).
  final Map<String, dynamic> logData;

  const OrgSessionLogPayload({
    required this.peakMembers,
    required this.totalJoins,
    required this.durationS,
    required this.logData,
  });
}
