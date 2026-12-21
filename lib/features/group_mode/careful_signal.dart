import 'dart:typed_data';

/// Careful mode on the wire. Pure Dart, injected time, no I/O.
///
/// Rides on the heartbeat packets that already flow both ways, so no new
/// packet type exists and an older app, which ignores heartbeat payloads, just
/// does not follow it (a new app must never assume that every phone does).
///
///   guest → host: payload `[flags]`, bit 0 = "careful mode is on on this phone"
///   host → guests: payload `[flags]`, bit 0 = "careful mode is on in this show"
///
/// The host only ever tells guests THAT the mode is on, never which phone asked
/// for it: that is health information.
class CarefulSignal {
  const CarefulSignal._();

  static const int carefulBit = 0x01;

  /// A heartbeat payload carrying [careful]. Off is the empty payload an older
  /// app sends, so "off" looks identical to "never heard of it".
  static Uint8List encode({required bool careful}) =>
      careful ? Uint8List.fromList([carefulBit]) : Uint8List(0);

  /// True only for a payload that sets the careful bit. Anything else,
  /// including the empty heartbeat of an older app, is false.
  static bool decode(Uint8List payload) =>
      payload.isNotEmpty && (payload[0] & carefulBit) != 0;
}

/// Host side: which guests have careful mode on right now.
///
/// A guest flagging careful re-sends every [CarefulAggregator.guestResendMs];
/// the flag lapses after [expireAfterMs] of silence, so a guest that leaves or
/// loses its radio no longer holds the whole show calm.
class CarefulAggregator {
  static const int guestResendMs = 5000;
  static const int expireAfterMs = 20000;

  /// Sender-chosen keys must not grow the map without bound.
  static const int maxTracked = 256;

  final Map<String, int> _flaggedAtMs = {};

  /// A heartbeat from [source] at [nowMs] with its decoded flag.
  void report(String source, bool careful, int nowMs) {
    if (!careful) {
      _flaggedAtMs.remove(source);
      return;
    }
    if (!_flaggedAtMs.containsKey(source) && _flaggedAtMs.length >= maxTracked) {
      _flaggedAtMs.remove(_flaggedAtMs.keys.first);
    }
    _flaggedAtMs[source] = nowMs;
  }

  /// The guest left the show.
  void remove(String source) => _flaggedAtMs.remove(source);

  /// True when any guest flagged careful within [expireAfterMs].
  bool anyActive(int nowMs) {
    _flaggedAtMs.removeWhere((_, t) => nowMs - t > expireAfterMs);
    return _flaggedAtMs.isNotEmpty;
  }

  void clear() => _flaggedAtMs.clear();
}
