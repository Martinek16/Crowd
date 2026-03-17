import 'dart:convert';
import 'package:flutter/material.dart' show IconData;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

enum AudienceInteractionType { raffle, message, poll }

/// A saved audience interaction template (raffle config, message, or poll).
class AudienceInteraction {
  final String id;
  final AudienceInteractionType type;

  /// Raffle: label shown on screen. Message: subject line. Poll: question text.
  final String title;

  /// Message body (message type only).
  final String body;

  /// How long to show on guests' screens in seconds (0 = until dismissed).
  final int durationSecs;

  /// Poll answer options (poll type only, 2–4 entries).
  final List<String> options;

  const AudienceInteraction({
    required this.id,
    required this.type,
    required this.title,
    this.body = '',
    this.durationSecs = 10,
    this.options = const [],
  });

  AudienceInteraction copyWith({
    String? title,
    String? body,
    int? durationSecs,
    List<String>? options,
  }) =>
      AudienceInteraction(
        id:           id,
        type:         type,
        title:        title ?? this.title,
        body:         body ?? this.body,
        durationSecs: durationSecs ?? this.durationSecs,
        options:      options ?? this.options,
      );

  Map<String, dynamic> toJson() => {
    'id':   id,
    'type': type.name,
    'title': title,
    if (body.isNotEmpty) 'body': body,
    if (durationSecs != 10) 'dur': durationSecs,
    if (options.isNotEmpty) 'opts': options,
  };

  factory AudienceInteraction.fromJson(Map<String, dynamic> j) =>
      AudienceInteraction(
        id:   j['id'] as String,
        type: AudienceInteractionType.values.firstWhere(
          (t) => t.name == j['type'],
          orElse: () => AudienceInteractionType.message,
        ),
        title:        j['title'] as String? ?? '',
        body:         j['body']  as String? ?? '',
        durationSecs: j['dur']   as int?    ?? 10,
        options:      (j['opts'] as List<dynamic>?)
                          ?.map((e) => e as String)
                          .toList() ??
                      [],
      );

  /// JSON payload sent over UDP to guests.
  Map<String, dynamic> toPacketJson({int? raffleWinner}) {
    final map = <String, dynamic>{'t': type.name};
    switch (type) {
      case AudienceInteractionType.raffle:
        map['label']  = title.isEmpty ? 'Winner' : title;
        if (raffleWinner != null) map['winner'] = raffleWinner;
        map['dur'] = durationSecs;
      case AudienceInteractionType.message:
        if (title.isNotEmpty) map['title'] = title;
        map['body'] = body;
        map['dur']  = durationSecs;
      case AudienceInteractionType.poll:
        map['id']   = id;
        map['q']    = title;
        map['opts'] = options;
        map['dur']  = durationSecs;
    }
    return map;
  }

  IconData get icon {
    switch (type) {
      case AudienceInteractionType.raffle:  return _icon(0xe1b4); // casino
      case AudienceInteractionType.message: return _icon(0xe159); // chat_bubble_outline
      case AudienceInteractionType.poll:    return _icon(0xe471); // poll
    }
  }

  // Helper: IconData from codepoint (avoids importing material in this file)
  static IconData _icon(int cp) => IconData(cp, fontFamily: 'MaterialIcons');
}

// ── Persistent store ───────────────────────────────────────────────────────────

class AudienceInteractionStore {
  static const _key  = 'audience_interactions_v1';
  static const _uuid = Uuid();

  static String newId() => _uuid.v4();

  static Future<List<AudienceInteraction>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw   = prefs.getString(_key);
    if (raw == null) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .map((e) => AudienceInteraction.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> save(List<AudienceInteraction> items) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key,
      jsonEncode(items.map((i) => i.toJson()).toList()),
    );
  }
}
