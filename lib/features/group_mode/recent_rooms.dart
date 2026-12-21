import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

/// Lightweight persistence for recently joined rooms.
class RecentRooms {
  RecentRooms._();

  static const _key = 'recent_rooms_v1';
  static const _max = 5;

  /// Most recently joined room code in this app process (used by Home's
  /// 1-tap Rejoin state when returning from Stage Mode).
  static String? lastJoinedCode;

  static Future<void> add(String code, String name) async {
    lastJoinedCode = code;
    final prefs = await SharedPreferences.getInstance();
    final list = _decode(prefs);
    list.removeWhere((r) => r['code'] == code);
    list.insert(0, {'code': code, 'name': name});
    if (list.length > _max) list.removeLast();
    await prefs.setString(_key, jsonEncode(list));
  }

  static Future<List<({String code, String name})>> load() async {
    final prefs = await SharedPreferences.getInstance();
    return _decode(prefs)
        .map((e) => (code: e['code']!, name: e['name']!))
        .toList();
  }

  static List<Map<String, String>> _decode(SharedPreferences prefs) {
    try {
      final raw = prefs.getString(_key);
      if (raw == null) return [];
      return (jsonDecode(raw) as List)
          .map((e) => Map<String, String>.from(e as Map))
          .toList();
    } catch (_) {
      return [];
    }
  }
}
