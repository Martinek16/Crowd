import 'dart:math';
import '../../common/models.dart';
export '../../common/models.dart' show VisualizerRole;

/// The most phones one host can carry.
///
/// A technical ceiling, not a setting: Wi-Fi Aware and the UDP fan-out both
/// stop being reliable past this, and the host UI no longer offers a stepper —
/// a number the host could lower only made their own show smaller. A guest who
/// arrives at the ceiling is rejected with `eventErrFull`; `GroupRepository`
/// enforces it, this only declares it.
const int hostMaxGuests = 25;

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

  /// Shared UUIDv4 generated once per hosted show and distributed in `JOIN_ACK`
  /// so telemetry correlates all client `app_sessions` with the host show.
  final String? groupSessionId;

  /// Host's "Half opposite" choice (issue-104, dark `grp_invert_enabled`):
  /// half the guests show the other palette colour. Not on the beacon; it
  /// reaches guests in `settingsSync` byte 16.
  final bool invertHalf;

  /// The host's palette ([ColorPalette] index) when the show started, sent on
  /// the beacon (`pal`) so a guest's show page can wear it before connecting.
  /// Null from a host that does not send it; the guest then keeps its own.
  final int? paletteIndex;

  /// The two colours of a custom palette (`RRGGBBRRGGBB`); null for a curated
  /// one, which the index alone describes.
  final String? paletteColorsHex;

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
    this.groupSessionId,
    this.invertHalf = false,
    this.paletteIndex,
    this.paletteColorsHex,
  });

  bool get isHost => role == VisualizerRole.host;
  bool get isClient => role == VisualizerRole.client;

  /// Generates a contextual, intelligent event name tailored to time, day,
  /// holidays, seasons, and concert vibes (e.g. "Midnight Rave", "Neon Lights",
  /// "Friday Beats", "New Year Countdown").
  static String generateEventName() {
    final random = Random();
    final now = DateTime.now();
    final h = now.hour;
    final m = now.month;
    final d = now.day;
    final weekday = now.weekday; // 1 = Mon, 5 = Fri, 6 = Sat, 7 = Sun

    // 1. Holiday & Seasonal Themes
    if (m == 12) {
      if (d >= 28) {
        const nyVibes = ['New Year', 'Midnight', 'Countdown', 'Grand', 'Electric', 'Golden'];
        const nyEvents = ['Countdown', 'Eve Bash', 'Rave', 'Glow', 'Celebration', 'Party'];
        return '${nyVibes[random.nextInt(nyVibes.length)]} ${nyEvents[random.nextInt(nyEvents.length)]}';
      }
      const decVibes = ['Holiday', 'Winter', 'Frosty', 'Festive', 'Velvet', 'Midnight', 'Aurora'];
      const decEvents = ['Lights', 'Party', 'Bash', 'Glow', 'Night', 'Session'];
      return '${decVibes[random.nextInt(decVibes.length)]} ${decEvents[random.nextInt(decEvents.length)]}';
    } else if (m == 10 && d >= 25) {
      const spkVibes = ['Spooky', 'Haunted', 'Midnight', 'Shadow', 'Dark', 'Electric'];
      const spkEvents = ['Rave', 'Night', 'Bash', 'Frenzy', 'Glow'];
      return '${spkVibes[random.nextInt(spkVibes.length)]} ${spkEvents[random.nextInt(spkEvents.length)]}';
    } else if (m >= 6 && m <= 8) {
      // Summer festivals & open-air
      const summerVibes = ['Summer', 'Sunset', 'Beach', 'Tropical', 'Poolside', 'Open Air', 'Golden Hour', 'Solstice'];
      const summerEvents = ['Rave', 'Jam', 'Session', 'Vibes', 'Party', 'Festival', 'Beats'];
      if (random.nextBool()) {
        return '${summerVibes[random.nextInt(summerVibes.length)]} ${summerEvents[random.nextInt(summerEvents.length)]}';
      }
    }

    // 2. Day-part & Time Context (Concert/Party oriented)
    final List<String> contextualVibes;
    final List<String> contextualEvents;

    if (h >= 22 || h < 4) {
      // Late night / Peak party hours
      contextualVibes = [
        'Midnight', 'After Dark', 'Neon', 'Electric', 'Warehouse', 'Underground',
        'Cosmic', 'Bassline', 'Velvet', 'Moonlit', 'Starlit', 'Secret', 'Dark',
      ];
      contextualEvents = ['Rave', 'Session', 'Frenzy', 'Beat', 'Night', 'Groove', 'Lights', 'Party'];
    } else if (h >= 17) {
      // Evening / Warmup / Prime concert time
      contextualVibes = [
        'Sunset', 'Golden', 'Rooftop', 'Downtown', 'City Lights', 'Glow',
        'Neon', 'Skyline', 'Riverside', 'Electric',
        if (weekday == 5) 'Friday',
        if (weekday == 6) 'Saturday',
      ];
      contextualEvents = ['Party', 'Set', 'Session', 'Beats', 'Show', 'Jam', 'Bash', 'Night'];
    } else {
      // Daytime / Afternoon gatherings (never awkward morning names)
      contextualVibes = [
        'Open Air', 'Garden', 'Backyard', 'Poolside', 'Lakeside', 'Sunlit',
        'Tropical', 'Retro', 'Vintage', 'Chill', 'Acoustic',
      ];
      contextualEvents = ['Social', 'Jam', 'Gathering', 'Vibes', 'Hangout', 'Session', 'Mixer'];
    }

    final vibe = contextualVibes[random.nextInt(contextualVibes.length)];
    final event = contextualEvents[random.nextInt(contextualEvents.length)];
    return '$vibe $event';
  }
}
