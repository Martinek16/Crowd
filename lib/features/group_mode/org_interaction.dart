import 'dart:convert';
import 'package:flutter/material.dart' show IconData;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

enum AudienceInteractionType { raffle, message, poll }

/// A saved audience interaction template (raffle config, message, or poll).
class AudienceInteraction {
  final String id;
  final AudienceInteractionType type;

  /// Raffle: label shown on screen. Poll: question text. (Unused for message.)
  final String title;

  /// Message body (message type only).
  final String body;

  /// Raffle: how many winners to pick (default 1).
  final int winnerCount;

  /// Poll answer options (poll type only, 2–4 entries).
  final List<String> options;

  /// Whether this interaction is pinned to the dashboard quick bar.
  final bool pinned;

  const AudienceInteraction({
    required this.id,
    required this.type,
    required this.title,
    this.body = '',
    this.winnerCount = 1,
    this.options = const [],
    this.pinned = true,
  });

  AudienceInteraction copyWith({
    String? title,
    String? body,
    int? winnerCount,
    List<String>? options,
    bool? pinned,
  }) =>
      AudienceInteraction(
        id:          id,
        type:        type,
        title:       title       ?? this.title,
        body:        body        ?? this.body,
        winnerCount: winnerCount ?? this.winnerCount,
        options:     options     ?? this.options,
        pinned:      pinned      ?? this.pinned,
      );

  Map<String, dynamic> toJson() => {
    'id':    id,
    'type':  type.name,
    'title': title,
    if (body.isNotEmpty) 'body': body,
    if (winnerCount != 1) 'wc': winnerCount,
    if (options.isNotEmpty) 'opts': options,
    if (!pinned) 'pinned': false,
  };

  factory AudienceInteraction.fromJson(Map<String, dynamic> j) =>
      AudienceInteraction(
        id:   j['id'] as String,
        type: AudienceInteractionType.values.firstWhere(
          (t) => t.name == j['type'],
          orElse: () => AudienceInteractionType.message,
        ),
        title:       j['title']  as String? ?? '',
        body:        j['body']   as String? ?? '',
        winnerCount: j['wc']     as int?    ?? 1,
        options:     (j['opts']  as List<dynamic>?)
                         ?.map((e) => e as String)
                         .toList() ??
                     [],
        pinned: j['pinned'] as bool? ?? true,
      );

  /// JSON payload sent over UDP to guests.
  Map<String, dynamic> toPacketJson({int? raffleWinner}) {
    final map = <String, dynamic>{'t': type.name};
    switch (type) {
      case AudienceInteractionType.raffle:
        map['label']  = title.isEmpty ? 'Winner' : title;
        if (raffleWinner != null) map['winner'] = raffleWinner;
        map['wc'] = winnerCount;
      case AudienceInteractionType.message:
        map['body'] = body;
      case AudienceInteractionType.poll:
        map['id']   = id;
        map['q']    = title;
        map['opts'] = options;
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
  static const _uuid = Uuid();

  static String _key(String eventId) => 'audience_interactions_v1_$eventId';

  static String newId() => _uuid.v4();

  static Future<List<AudienceInteraction>> load(String eventId) async {
    final prefs = await SharedPreferences.getInstance();
    final raw   = prefs.getString(_key(eventId));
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

  static Future<void> save(String eventId, List<AudienceInteraction> items) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key(eventId),
      jsonEncode(items.map((i) => i.toJson()).toList()),
    );
  }
}
