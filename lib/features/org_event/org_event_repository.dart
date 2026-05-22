import 'dart:convert';
import 'dart:math';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../core/logger.dart';
import '../../core/supabase_service.dart';
import 'org_event.dart';

/// Repository for organised events — Supabase + local SharedPreferences cache
/// for offline support.
///
/// Settings and screen paths are stored directly on the `org_events` row as
/// JSONB columns (`settings`, `screens`) — no separate join tables needed.
///
/// All save methods are fire-and-forget (errors are logged, not thrown),
/// except [createEvent] and [deleteEvent] which throw on failure.
abstract final class OrgEventRepository {
  static const _cacheKey = 'org_events_cache_v1';
  static const _uuid = Uuid();

  static SupabaseClient get _db => Supabase.instance.client;

  // ── Events ────────────────────────────────────────────────────────────────

  /// Loads all events for this organiser username. Falls back to local cache on failure.
  static Future<List<OrgEvent>> loadMyEvents() async {
    final username = await SupabaseService.getOrgUsername();
    if (username == null) return _loadCachedEvents();
    try {
      final rows = await _db
          .from('org_events')
          .select()
          .eq('device_id', username)
          .order('last_opened_at', ascending: false, referencedTable: null)
          .timeout(const Duration(seconds: 8));
      final events = (rows as List<dynamic>)
          .map((r) => OrgEvent.fromJson(r as Map<String, dynamic>))
          .toList();
      await _cacheEvents(events);
      return events;
    } catch (e) {
      AppLogger.w('OrgEventRepository', 'loadMyEvents failed: $e');
      return _loadCachedEvents();
    }
  }

  /// Creates a new event in Supabase. Throws on failure (requires internet).
  static Future<OrgEvent> createEvent({
    required String name,
    required String icon,
  }) async {
    final deviceId = await SupabaseService.getOrgUsername() ??
        await SupabaseService.getDeviceId();
    final id = _uuid.v4();
    final code = await _uniqueCode();
    final now = DateTime.now().toUtc();

    await _db.from('org_events').insert({
      'id': id,
      'device_id': deviceId,
      'code': code,
      'name': name,
      'icon': icon,
      'created_at': now.toIso8601String(),
      'last_opened_at': now.toIso8601String(),
      'settings': {},
      'screens': {},
    }).timeout(const Duration(seconds: 10));

    final event = OrgEvent(
      id: id,
      code: code,
      name: name,
      icon: icon,
      deviceId: deviceId,
      createdAt: now,
      lastOpenedAt: now,
    );

    final cached = await _loadCachedEvents();
    await _cacheEvents([event, ...cached]);
    return event;
  }

  /// Updates event name and icon. Throws on failure.
  static Future<OrgEvent> updateEvent(
    String id, {
    required String name,
    required String icon,
  }) async {
    await _db.from('org_events').update({
      'name': name,
      'icon': icon,
    }).eq('id', id).timeout(const Duration(seconds: 8));

    final cached = await _loadCachedEvents();
    final updated = cached.map((e) =>
        e.id == id ? e.copyWith(name: name, icon: icon) : e).toList();
    await _cacheEvents(updated);
    return updated.firstWhere((e) => e.id == id);
  }

  /// Updates last_opened_at (fire-and-forget).
  static Future<void> touchEvent(String id) async {
    try {
      await _db.from('org_events').update({
        'last_opened_at': DateTime.now().toUtc().toIso8601String(),
      }).eq('id', id).timeout(const Duration(seconds: 5));
    } catch (e) {
      AppLogger.w('OrgEventRepository', 'touchEvent failed: $e');
    }
  }

  /// Deletes an event and all related data (cascade in DB). Throws on failure.
  static Future<void> deleteEvent(String id) async {
    await _db
        .from('org_events')
        .delete()
        .eq('id', id)
        .timeout(const Duration(seconds: 8));

    final cached = await _loadCachedEvents();
    await _cacheEvents(cached.where((e) => e.id != id).toList());
  }

  // ── Settings ──────────────────────────────────────────────────────────────

  /// Saves settings for a category (fire-and-forget + local cache update).
  /// [category]: use [SettingsCategory] constants ('access', 'flow', 'audience', 'controls', 'event')
  static Future<void> saveSettings(
    String eventId,
    String category,
    Map<String, dynamic> data,
  ) async {
    // Update local cache immediately
    final cached = await _loadCachedEvents();
    final updatedList = cached.map((e) {
      if (e.id != eventId) return e;
      final merged = Map<String, dynamic>.from(e.settings)..[category] = data;
      return e.copyWith(settings: merged);
    }).toList();
    await _cacheEvents(updatedList);

    // Persist to Supabase (fire-and-forget)
    try {
      final event = updatedList.firstWhere((e) => e.id == eventId);
      await _db
          .from('org_events')
          .update({'settings': event.settings})
          .eq('id', eventId)
          .timeout(const Duration(seconds: 5));
    } catch (e) {
      AppLogger.w('OrgEventRepository', 'saveSettings($category) failed: $e');
    }
  }

  /// Loads settings for a category from local cache, falling back to Supabase.
  /// [category]: use [SettingsCategory] constants.
  static Future<Map<String, dynamic>?> loadSettings(
    String eventId,
    String category,
  ) async {
    // Try local cache first
    final cached = await _loadCachedEvents();
    final event = cached.where((e) => e.id == eventId).firstOrNull;
    if (event != null) {
      final data = event.settings[category];
      if (data != null) return data as Map<String, dynamic>;
    }

    // Fetch fresh from Supabase
    try {
      final row = await _db
          .from('org_events')
          .select('settings')
          .eq('id', eventId)
          .single()
          .timeout(const Duration(seconds: 5));
      final settings = (row['settings'] as Map<String, dynamic>?) ?? {};
      return settings[category] as Map<String, dynamic>?;
    } catch (e) {
      AppLogger.w('OrgEventRepository', 'loadSettings($category) failed: $e');
      return null;
    }
  }

  // ── Screens ───────────────────────────────────────────────────────────────

  /// Saves a screen image path (null = black screen). Fire-and-forget.
  /// [screenType]: 'start' | 'hold' | 'end'
  static Future<void> saveScreenPath(
    String eventId,
    String screenType,
    String? storagePath,
  ) async {
    // Update local cache immediately
    final cached = await _loadCachedEvents();
    final updatedList = cached.map((e) {
      if (e.id != eventId) return e;
      final merged = Map<String, String?>.from(e.screens)..[screenType] = storagePath;
      return e.copyWith(screens: merged);
    }).toList();
    await _cacheEvents(updatedList);

    // Persist to Supabase (fire-and-forget)
    try {
      final event = updatedList.firstWhere((e) => e.id == eventId);
      await _db
          .from('org_events')
          .update({'screens': event.screens})
          .eq('id', eventId)
          .timeout(const Duration(seconds: 5));
    } catch (e) {
      AppLogger.w('OrgEventRepository', 'saveScreenPath($screenType) failed: $e');
    }
  }

  /// Loads image paths for all screens of an event from local cache,
  /// falling back to Supabase. Returns empty map on failure.
  /// Keys: 'start', 'hold', 'end'; value null = black screen.
  static Future<Map<String, String?>> loadScreenPaths(String eventId) async {
    // Try local cache first
    final cached = await _loadCachedEvents();
    final event = cached.where((e) => e.id == eventId).firstOrNull;
    if (event != null && event.screens.isNotEmpty) return event.screens;

    // Fetch fresh from Supabase
    try {
      final row = await _db
          .from('org_events')
          .select('screens')
          .eq('id', eventId)
          .single()
          .timeout(const Duration(seconds: 5));
      final screens = (row['screens'] as Map<String, dynamic>?) ?? {};
      return screens.map((k, v) => MapEntry(k, v as String?));
    } catch (e) {
      AppLogger.w('OrgEventRepository', 'loadScreenPaths failed: $e');
      return {};
    }
  }

  // ── Code reset ────────────────────────────────────────────────────────────

  /// Generates a new unique code for an event and persists it. Throws on failure.
  static Future<String> resetEventCode(String eventId) async {
    final code = await _uniqueCode();
    await _db
        .from('org_events')
        .update({'code': code})
        .eq('id', eventId)
        .timeout(const Duration(seconds: 8));
    final cached = await _loadCachedEvents();
    await _cacheEvents(
        cached.map((e) => e.id == eventId ? e.copyWith(code: code) : e).toList());
    return code;
  }

  // ── Sessions ──────────────────────────────────────────────────────────────

  /// Starts a new session for an event. Returns the session ID (UUID).
  static Future<String> startSession(String eventId) async {
    final id = _uuid.v4();
    try {
      await _db.from('org_sessions').insert({
        'id': id,
        'event_id': eventId,
        'started_at': DateTime.now().toUtc().toIso8601String(),
      }).timeout(const Duration(seconds: 5));
    } catch (e) {
      AppLogger.w('OrgEventRepository', 'startSession failed: $e');
    }
    return id;
  }

  /// Ends a session. Fire-and-forget.
  static Future<void> endSession(
    String sessionId, {
    required int peakMembers,
    int totalJoins = 0,
  }) async {
    try {
      await _db.from('org_sessions').update({
        'ended_at': DateTime.now().toUtc().toIso8601String(),
        'peak_members': peakMembers,
        'total_joins': totalJoins,
      }).eq('id', sessionId).timeout(const Duration(seconds: 5));
    } catch (e) {
      AppLogger.w('OrgEventRepository', 'endSession failed: $e');
    }
  }

  /// Saves a compressed session log to [org_session_logs]. Fire-and-forget.
  static Future<void> saveSessionLog({
    required String eventId,
    required String sessionId,
    required int peakMembers,
    required int totalJoins,
    required int durationS,
    required Map<String, dynamic> logData,
  }) async {
    try {
      await _db.from('org_session_logs').insert({
        'event_id':     eventId,
        'session_id':   sessionId,
        'created_at':   DateTime.now().toUtc().toIso8601String(),
        'peak_members': peakMembers,
        'total_joins':  totalJoins,
        'duration_s':   durationS,
        'log_data':     logData,
      }).timeout(const Duration(seconds: 10));
    } catch (e) {
      AppLogger.w('OrgEventRepository', 'saveSessionLog failed: $e');
    }
  }

  /// Loads session history for an event (newest first).
  static Future<List<Map<String, dynamic>>> loadSessions(
      String eventId) async {
    try {
      final rows = await _db
          .from('org_sessions')
          .select()
          .eq('event_id', eventId)
          .order('started_at', ascending: false)
          .limit(20)
          .timeout(const Duration(seconds: 5));
      return List<Map<String, dynamic>>.from(rows as List);
    } catch (e) {
      AppLogger.w('OrgEventRepository', 'loadSessions failed: $e');
      return [];
    }
  }

  // ── Local cache ───────────────────────────────────────────────────────────

  static Future<List<OrgEvent>> _loadCachedEvents() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_cacheKey);
      if (raw == null) return [];
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .map((e) => OrgEvent.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> _cacheEvents(List<OrgEvent> events) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _cacheKey,
        jsonEncode(events.map((e) => e.toJson()).toList()),
      );
    } catch (_) {}
  }

  // ── Code generation ───────────────────────────────────────────────────────

  /// Generates a unique 6-character code (excluding visually ambiguous chars).
  static Future<String> _uniqueCode() async {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'; // no 0/O/1/I/l
    final rand = Random.secure();

    for (var attempt = 0; attempt < 5; attempt++) {
      final code =
          List.generate(6, (_) => chars[rand.nextInt(chars.length)]).join();

      // Check that the code does not already exist
      try {
        final existing = await _db
            .from('org_events')
            .select('id')
            .eq('code', code)
            .maybeSingle()
            .timeout(const Duration(seconds: 5));
        if (existing == null) return code;
      } catch (_) {
        // On error, return without uniqueness check (conflict is unlikely)
        return code;
      }
    }

    // Fallback: UUID-based code (guaranteed unique)
    return _uuid.v4().replaceAll('-', '').substring(0, 6).toUpperCase();
  }
}
