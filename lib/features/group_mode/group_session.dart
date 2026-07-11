import 'dart:math';
import '../../common/models.dart';
export '../../common/models.dart' show VisualizerRole;

class GroupSession {
  final String roomId;
  final VisualizerRole role;
  final String eventCode;
  final String eventName;
  final bool isPublic;
  final bool isLocked;
  final String? lockPin;
  /// Maximum number of guests allowed. null = unlimited.
  final int? maxGuests;
  /// Whether guests can independently change effects and colours.
  final bool allowGuestEffects;
  /// Whether guests can join after the show (visualization) has started.
  final bool allowLateJoin;
  /// Whether guests can join by typing a code (false = QR only).
  final bool allowCodeJoin;
  /// Whether host must manually approve each join request.
  final bool requireApproval;
  /// Whether guests should see a photosensitivity flash warning.
  final bool flashWarning;
  /// Waiting screen style: 0=Dark, 1=Branding. Sent to clients in joinAck + showPhase.
  final int holdingEffect;
  /// Initial show phase for the client: 0=waiting, 1=live. Set from joinAck.
  final int initialGuestPhase;
  /// Unix ms of scheduled start time; null = no schedule (manual start).
  final int? scheduledStartMs;

  /// Whether the show is live the instant hosting starts. True for immediate
  /// live events (Party / quick host) so guests see effects right after joining.
  /// Organized events set this false: they open a warmup lobby first and the
  /// host explicitly starts the show from the dashboard.
  final bool liveOnStart;

  /// Source IP address (or NAN peer ID) of the host — recorded from the
  /// joinAck so that VisualizerScreen can discard packets from other sources.
  /// Null when role == host (unused) or when source address was unavailable.
  final String? hostAddress;

  GroupSession({
    required this.roomId,
    required this.role,
    required this.eventCode,
    required this.eventName,
    required this.isPublic,
    required this.isLocked,
    this.lockPin,
    this.maxGuests,
    this.allowGuestEffects = false,
    this.allowLateJoin = true,
    this.allowCodeJoin = true,
    this.requireApproval = false,
    this.flashWarning = true,
    this.holdingEffect = 1,
    this.initialGuestPhase = 0,
    this.scheduledStartMs,
    this.hostAddress,
    this.liveOnStart = true,
  });

  bool get isHost => role == VisualizerRole.host;
  bool get isClient => role == VisualizerRole.client;

  /// Generates a room name that reads like a real event (e.g. "Rooftop Party",
  /// "Friday Session"). A vibe word + event type. Vibe words are timeless and
  /// fit any kind of gathering — no occasion-specific words (Holiday, Birthday,
  /// Carnival…). Day/time prefixes are taken from the *actual* current moment
  /// (real weekday or daypart), never random.
  static String generateEventName() {
    final random = Random();
    final now = DateTime.now();

    // Timeless place/aesthetic words — plausible for any kind of gathering.
    const vibes = [
      'Rooftop', 'Neon', 'Garden', 'Backyard', 'Downtown', 'Pool', 'Street',
      'Block', 'House', 'Disco', 'Tropical', 'Velvet', 'Golden', 'Electric',
      'Cosmic', 'Moonlit', 'Starlit', 'Secret', 'Warehouse', 'Open Air',
      'Riverside', 'Skyline', 'Glow', 'Wild', 'Aurora', 'Lakeside',
      'City Lights', 'Underground', 'Vintage', 'Retro', 'Beach', 'Sunset',
    ];

    // Real, current time word — actual weekday or daypart (never random).
    const weekdays = [
      'Monday', 'Tuesday', 'Wednesday', 'Thursday',
      'Friday', 'Saturday', 'Sunday',
    ];
    final int h = now.hour;
    final String daypart = h < 5
        ? 'Midnight'
        : h < 12
            ? 'Morning'
            : h < 17
                ? 'Afternoon'
                : h < 21
                    ? 'Evening'
                    : 'After Dark';
    final String timeVibe =
        random.nextBool() ? weekdays[now.weekday - 1] : daypart;

    // Event types — what's actually happening (kept generic).
    const events = [
      'Party', 'Rave', 'Bash', 'Night', 'Session', 'Vibes', 'Jam', 'Show',
      'Gathering', 'Groove', 'Social', 'Hangout', 'Set', 'Mixer', 'Meetup',
      'Lights', 'Live', 'Beat', 'Dance', 'Frenzy', 'Reunion',
    ];

    // ~40% of the time use the real current day/daypart; else a timeless vibe.
    final String vibe =
        random.nextInt(5) < 2 ? timeVibe : vibes[random.nextInt(vibes.length)];

    return '$vibe ${events[random.nextInt(events.length)]}';
  }
}
