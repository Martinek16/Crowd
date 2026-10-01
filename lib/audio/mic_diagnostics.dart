import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';

/// Snapshot of the device's microphone-related state at one point in time.
/// Fields are nullable because not every platform reports every field.
class MicDiagnostics {
  /// "granted" | "denied" | "undetermined"
  final String? permission;

  /// Android: "normal" | "inCall" | "inCommunication" | "ringtone".
  /// iOS: derived from [otherAudioPlaying] + [secondaryAudioHint].
  final String? audioMode;

  /// Android only. "normal" | "silent" | "vibrate".
  final String? ringerMode;

  /// Android only — `AudioManager.isMicrophoneMute`.
  final bool? micMuted;

  /// Android only — number of active recording clients (other apps recording).
  /// -1 when not supported / not measurable.
  final int? activeRecorders;

  /// iOS only — `AVAudioSession.isOtherAudioPlaying`.
  final bool? otherAudioPlaying;

  /// iOS only — `secondaryAudioShouldBeSilencedHint` (call/Siri/etc.).
  final bool? secondaryAudioHint;

  /// Battery saver / low power mode is active.
  final bool? powerSaveMode;

  /// iOS only — system output volume (0..1). 0 typically means muted.
  final double? outputVolume;

  /// iOS only — whether any input route is currently available.
  final bool? hasInput;

  const MicDiagnostics({
    this.permission,
    this.audioMode,
    this.ringerMode,
    this.micMuted,
    this.activeRecorders,
    this.otherAudioPlaying,
    this.secondaryAudioHint,
    this.powerSaveMode,
    this.outputVolume,
    this.hasInput,
  });

  factory MicDiagnostics.fromMap(Map<dynamic, dynamic> map) {
    return MicDiagnostics(
      permission: map['permission'] as String?,
      audioMode: map['audioMode'] as String?,
      ringerMode: map['ringerMode'] as String?,
      micMuted: map['micMuted'] as bool?,
      activeRecorders: (map['activeRecorders'] as num?)?.toInt(),
      otherAudioPlaying: map['otherAudioPlaying'] as bool?,
      secondaryAudioHint: map['secondaryAudioHint'] as bool?,
      powerSaveMode: map['powerSaveMode'] as bool?,
      outputVolume: (map['outputVolume'] as num?)?.toDouble(),
      hasInput: map['hasInput'] as bool?,
    );
  }

  /// Returns the most likely cause text for the silence overlay, or null if
  /// nothing specific stands out (caller should fall back to a generic list).
  String? probableCause() {
    if (permission == 'denied') {
      return 'Microphone permission is denied.';
    }
    if (permission == 'undetermined') {
      return 'Microphone permission has not been granted yet.';
    }
    if (micMuted == true) {
      return 'Microphone is muted at the system level.';
    }
    if (hasInput == false) {
      return 'No microphone input is available on this device right now.';
    }
    // Another app holds the audio session (call, recorder, meeting…)
    if (audioMode == 'inCall' || audioMode == 'inCommunication') {
      return 'Another app is using the microphone (active call or voice session).';
    }
    if ((activeRecorders ?? 0) > 1) {
      // > 1 because our own AudioRecord typically counts as one
      return 'Another app is recording audio at the same time.';
    }
    if (secondaryAudioHint == true) {
      return 'The system asked apps to mute (a call, Siri, or other interruption is active).';
    }
    if (otherAudioPlaying == true && audioMode != 'normal') {
      return 'Another app is currently using the audio session.';
    }
    if (powerSaveMode == true) {
      return 'Battery saver / low power mode may be throttling microphone capture.';
    }
    if (ringerMode == 'silent') {
      return 'Phone is in silent mode — this does not block mic capture, but check it anyway.';
    }
    if (outputVolume != null && outputVolume! <= 0.001) {
      return 'System output volume is 0 — likely the mute switch is on or volume is fully down.';
    }
    return null;
  }
}

/// Thin wrapper around the `crowd/audio_state` platform channel for
/// one-shot mic diagnostic snapshots.
class MicDiagnosticsService {
  static const _channel = MethodChannel('crowd/audio_state');

  /// Returns a best-effort diagnostic snapshot. Never throws — on failure
  /// (e.g. platform doesn't support the call) returns null.
  static Future<MicDiagnostics?> fetch() async {
    try {
      final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>('getMicDiagnostics');
      if (raw == null) return null;
      return MicDiagnostics.fromMap(raw);
    } on PlatformException catch (e) {
      debugPrint('MicDiagnostics: platform error: ${e.message}');
      return null;
    } catch (e) {
      debugPrint('MicDiagnostics: unexpected error: $e');
      return null;
    }
  }
}
