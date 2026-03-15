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
  /// Whether guests should see a photosensitivity flash warning.
  final bool flashWarning;
  /// Waiting screen style: 0=Dark, 1=Branding. Sent to clients in joinAck + showPhase.
  final int holdingEffect;
  /// Initial show phase for the client: 0=waiting, 1=live. Set from joinAck.
  final int initialGuestPhase;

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
    this.flashWarning = true,
    this.holdingEffect = 1,
    this.initialGuestPhase = 0,
  });

  bool get isHost => role == VisualizerRole.host;
  bool get isClient => role == VisualizerRole.client;
}
