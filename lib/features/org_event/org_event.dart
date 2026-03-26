/// Data model for an organised event — a reusable template the organiser can run multiple times.
class OrgEvent {
  final String id;
  final String code;
  final String name;
  final String icon;
  final String deviceId;
  final DateTime createdAt;
  final DateTime? lastOpenedAt;

  /// Persisted settings keyed by category ('access', 'flow', 'audience', 'controls').
  final Map<String, dynamic> settings;

  /// Persisted screen image storage paths keyed by screen type ('start', 'hold', 'end').
  /// A null value means "black screen" (no image chosen yet).
  final Map<String, String?> screens;

  const OrgEvent({
    required this.id,
    required this.code,
    required this.name,
    required this.icon,
    required this.deviceId,
    required this.createdAt,
    this.lastOpenedAt,
    this.settings = const {},
    this.screens = const {},
  });

  OrgEvent copyWith({
    String? code,
    String? name,
    String? icon,
    DateTime? lastOpenedAt,
    Map<String, dynamic>? settings,
    Map<String, String?>? screens,
  }) =>
      OrgEvent(
        id: id,
        code: code ?? this.code,
        name: name ?? this.name,
        icon: icon ?? this.icon,
        deviceId: deviceId,
        createdAt: createdAt,
        lastOpenedAt: lastOpenedAt ?? this.lastOpenedAt,
        settings: settings ?? this.settings,
        screens: screens ?? this.screens,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'code': code,
        'name': name,
        'icon': icon,
        'device_id': deviceId,
        'created_at': createdAt.toIso8601String(),
        if (lastOpenedAt != null)
          'last_opened_at': lastOpenedAt!.toIso8601String(),
        'settings': settings,
        'screens': screens,
      };

  factory OrgEvent.fromJson(Map<String, dynamic> j) => OrgEvent(
        id: j['id'] as String,
        code: j['code'] as String,
        name: j['name'] as String,
        icon: (j['icon'] as String?) ?? '🎉',
        deviceId: (j['device_id'] as String?) ?? '',
        createdAt: DateTime.parse(j['created_at'] as String),
        lastOpenedAt: j['last_opened_at'] != null
            ? DateTime.parse(j['last_opened_at'] as String)
            : null,
        settings: (j['settings'] as Map<String, dynamic>?) ?? {},
        screens: (j['screens'] as Map<String, dynamic>?)
                ?.map((k, v) => MapEntry(k, v as String?)) ??
            {},
      );
}
