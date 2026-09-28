import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import '../../common/models.dart';

class OrgPreset {
  final String id;
  final String name;
  final ColorPalette palette;
  final EffectStyle effect;
  final Color? customColor1;
  final Color? customColor2;
  final Color? customColor3;
  /// Whether this preset is pinned to the quick-access strip above settings.
  final bool pinned;

  const OrgPreset({
    required this.id,
    required this.name,
    required this.palette,
    required this.effect,
    this.customColor1,
    this.customColor2,
    this.customColor3,
    this.pinned = false,
  });

  OrgPreset copyWith({bool? pinned}) => OrgPreset(
    id:           id,
    name:         name,
    palette:      palette,
    effect:       effect,
    customColor1: customColor1,
    customColor2: customColor2,
    customColor3: customColor3,
    pinned:       pinned ?? this.pinned,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'palette': palette.name,
    'effect': effect.index,
    if (pinned) 'pinned': true,
    if (customColor1 != null) 'c1': customColor1!.toARGB32(),
    if (customColor2 != null) 'c2': customColor2!.toARGB32(),
    if (customColor3 != null) 'c3': customColor3!.toARGB32(),
  };

  factory OrgPreset.fromJson(Map<String, dynamic> j) => OrgPreset(
    id: j['id'] as String,
    name: j['name'] as String,
    palette: migrateRetiredPalette(ColorPalette.values.firstWhere(
      (p) => p.name == j['palette'],
      orElse: () => ColorPalette.nature,
    )),
    effect: EffectStyle.values[j['effect'] as int? ?? 0],
    pinned: j['pinned'] as bool? ?? false,
    customColor1: j['c1'] != null ? Color(j['c1'] as int) : null,
    customColor2: j['c2'] != null ? Color(j['c2'] as int) : null,
    customColor3: j['c3'] != null ? Color(j['c3'] as int) : null,
  );
}

class OrgPresetStore {
  static const _uuid = Uuid();

  static String _key(String eventId) => 'org_presets_v1_$eventId';

  static String newId() => _uuid.v4();

  static Future<List<OrgPreset>> load(String eventId) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key(eventId));
    if (raw == null) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .map((e) => OrgPreset.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> save(String eventId, List<OrgPreset> presets) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key(eventId),
      jsonEncode(presets.map((p) => p.toJson()).toList()),
    );
  }
}
