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
  });

  bool get isHost => role == VisualizerRole.host;
  bool get isClient => role == VisualizerRole.client;
}
