import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

/// The phone's own identity for the light show, and nothing else.
///
/// A random UUID generated on first launch and kept in preferences. It is
/// deliberately NOT ANDROID_ID, the advertising ID, the MAC or anything else
/// the platform hands out: those survive an uninstall and identify the device
/// across apps, and Crowd has no business holding one. This one dies with the
/// app's data.
///
/// The UUID itself never leaves the phone. What goes on the wire is
/// [seedFrom] — six hex characters, which is enough to draw the same avatar on
/// every phone in the room and far too little to point back at a device.
abstract final class DeviceAvatar {
  static const _key = 'device_avatar_uuid';

  /// The seed the user picked for themselves, when they have. It overrides the
  /// one derived from the UUID everywhere — the card, the beacon, the guest's
  /// list — because those must all draw the same phone.
  static const _chosenKey = 'device_avatar_seed';

  /// How many hex characters of the hash are broadcast.
  static const int seedLength = 6;

  static String? _cachedSeed;

  /// The seed for this install, loading it (or creating the UUID) on first
  /// call. Cached, because every beacon and every room card asks for it.
  static Future<String> seed() async {
    final cached = _cachedSeed;
    if (cached != null) return cached;
    try {
      final prefs = await SharedPreferences.getInstance();
      final chosen = prefs.getString(_chosenKey);
      if (chosen != null && chosen.length == seedLength) {
        return _cachedSeed = chosen;
      }
      var uuid = prefs.getString(_key);
      if (uuid == null || uuid.length < 8) {
        uuid = newUuid();
        await prefs.setString(_key, uuid);
      }
      return _cachedSeed = seedFrom(uuid);
    } catch (_) {
      // Preferences unavailable: a seed for this run only. A different avatar
      // next launch is better than no avatar and better than a crash.
      return _cachedSeed = seedFrom(newUuid());
    }
  }

  /// The seed already loaded, or null before [seed] has completed. For the
  /// synchronous paths — a beacon built on the way out cannot await.
  static String? get cachedSeed => _cachedSeed;

  /// A random v4-shaped UUID. `Random.secure()` where the platform has it,
  /// because this is the one value that must not be guessable from another
  /// device's.
  static String newUuid([Random? random]) {
    final rnd = random ?? _secure();
    String hex(int bytes) => List.generate(
      bytes,
      (_) => rnd.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    return '${hex(4)}-${hex(2)}-4${hex(2).substring(1)}-'
        'a${hex(2).substring(1)}-${hex(6)}';
  }

  static Random _secure() {
    try {
      return Random.secure();
    } catch (_) {
      return Random();
    }
  }

  /// [seedLength] hex characters derived from [uuid].
  ///
  /// FNV-1a, not a crypto hash: the seed only has to be stable and evenly
  /// spread, and pulling in `crypto` for six characters would be a dependency
  /// per avatar. It is one-way enough for the purpose — the UUID it came from
  /// is 122 bits and the seed carries 24 of them.
  static String seedFrom(String uuid) {
    var hash = 0x811c9dc5;
    for (final unit in uuid.codeUnits) {
      hash ^= unit;
      // 32-bit FNV prime multiply, masked back into range each step.
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    return hash.toRadixString(16).padLeft(8, '0').substring(0, seedLength);
  }

  /// A fresh icon, unrelated to the phone's UUID. The host taps the avatar to
  /// get one; there is no gallery to pick from, because twelve identicons side
  /// by side are twelve things to compare and none of them means anything.
  static String randomSeed() => seedFrom(newUuid());

  /// Take a seed as this phone's icon. Everything that draws the avatar reads
  /// [cachedSeed], so the card, the beacon and the guests' list all change
  /// together.
  static Future<void> choose(String seed) async {
    if (seed.length != seedLength) return;
    _cachedSeed = seed;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_chosenKey, seed);
    } catch (_) {
      // Preferences unavailable: the pick holds for this run.
    }
  }

  /// Test seam: forget the cached seed.
  static void resetForTest() => _cachedSeed = null;

  /// Drops the loaded seed, after "Delete my data" removed it from preferences.
  static void forget() => _cachedSeed = null;
}
