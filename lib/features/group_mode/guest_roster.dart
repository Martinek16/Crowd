/// Host-side guest bookkeeping for group mode, and the join rate limit that
/// both sides share. Pure Dart, injected time (`nowMs`), no I/O.
///
/// A guest is keyed by its "source": the NAN peer id for NAN traffic, the IP
/// for UDP. Two sets matter:
///   - accepted: counted as a member right now; pruned after [pruneAfterMs]
///     without a join or heartbeat (Wi-Fi drop, screen off, battery saver);
///   - known: was accepted at least once this session. A known guest that
///     comes back (heartbeat or auto-rejoin mid-show) is the same guest — it
///     already passed late-join, approval and QR-only checks once.
///
/// Before issue-12 a pruned guest's heartbeats were ignored and its auto-rejoin
/// in an allowLateJoin=false room was rejected 0x04, so a 45 s radio hiccup
/// threw a guest out of the show for good.
class GuestRoster {
  static const int pruneAfterMs = 45000;

  /// Known sources are kept for the session; bound them so sender-chosen keys
  /// (random-MAC NAN peer ids, spoofable UDP sources) cannot grow it forever.
  static const int maxKnown = 1024;

  final Set<String> _accepted = {};
  final Set<String> _known = {}; // insertion-ordered: first = oldest
  final Map<String, int> _lastSeenMs = {};

  /// The host itself plus every accepted guest.
  int get memberCount => 1 + _accepted.length;
  int get acceptedCount => _accepted.length;

  bool isAccepted(String source) => _accepted.contains(source);
  bool isKnown(String source) => _known.contains(source);

  /// Accept [source] (join or approval). Returns true only for a guest that
  /// was not counted yet, so rejoins never inflate the member count.
  bool accept(String source, int nowMs) {
    if (!_known.contains(source) && _known.length >= maxKnown) {
      _known.remove(_known.first);
    }
    _known.add(source);
    _lastSeenMs[source] = nowMs;
    return _accepted.add(source);
  }

  /// A heartbeat from [source]. An accepted guest only refreshes last-seen.
  /// A known-but-pruned guest is accepted again (returns true: the caller
  /// re-adds its routes) unless that would exceed [maxGuests]. An unknown
  /// source is ignored — a heartbeat is not a join.
  bool heartbeat(String source, int nowMs, {int? maxGuests}) {
    if (_accepted.contains(source)) {
      _lastSeenMs[source] = nowMs;
      return false;
    }
    if (!_known.contains(source)) return false;
    if (maxGuests != null && _accepted.length >= maxGuests) return false;
    return accept(source, nowMs);
  }

  /// The host could not listen for a while: every guest gets its full time
  /// again.
  void heardAll(int nowMs) => _lastSeenMs.updateAll((_, _) => nowMs);

  /// Drop guests silent for longer than [pruneAfterMs]. Returns the dropped
  /// sources; they stay known.
  List<String> prune(int nowMs) {
    final stale = [
      for (final e in _lastSeenMs.entries)
        if (nowMs - e.value > pruneAfterMs) e.key,
    ];
    for (final s in stale) {
      _lastSeenMs.remove(s);
      _accepted.remove(s);
    }
    return stale;
  }

  void reset() {
    _accepted.clear();
    _known.clear();
    _lastSeenMs.clear();
  }
}

/// Sliding-window join limit: at most [maxAttempts] per [windowMs] per source.
/// The host drops joins above it; a guest uses the same rule on itself so its
/// resends ([joinResendAtMs]) never produce a join the host would drop.
class JoinRateLimiter {
  static const int maxAttempts = 5;
  static const int windowMs = 60000;
  static const int maxSources = 256;

  final Map<String, List<int>> _attempts = {};

  int get sourceCount => _attempts.length;

  /// Records the attempt and returns true when [source] is under the limit;
  /// returns false (and records nothing) when it is over.
  bool tryAttempt(String source, int nowMs) {
    final list = _attempts[source];
    if (list != null) {
      list.removeWhere((t) => nowMs - t > windowMs);
      if (list.length >= maxAttempts) return false;
    }
    // Keys are sender-controlled and only pruned when the same sender returns,
    // so bound the map: past the cap, drop the oldest source.
    if (list == null && _attempts.length >= maxSources) {
      _attempts.remove(_attempts.keys.first);
    }
    (_attempts[source] ??= []).add(nowMs);
    return true;
  }

  /// The same bytes from the same source within this time are copies of one
  /// JOIN. Broadcast frames can wait in the access point for a few beacons
  /// (~0.3 s); a real resend is seconds away.
  static const int copyWindowMs = 1000;
  final Map<String, int> _joins = {};

  /// Whether [payload] is another copy of a JOIN already seen from [source].
  bool isCopy(String source, List<int> payload, int nowMs) {
    // abs(): a wall clock set back must not keep old entries alive.
    _joins.removeWhere((_, t) => (nowMs - t).abs() > copyWindowMs);
    final key = '$source ${String.fromCharCodes(payload)}';
    if (_joins.containsKey(key)) return true;
    if (_joins.length >= maxSources) _joins.remove(_joins.keys.first);
    _joins[key] = nowMs;
    return false;
  }

  void reset() {
    _attempts.clear();
    _joins.clear();
  }
}

/// When a guest sends its JOIN inside the 30 s wait: at the tap, then twice
/// more in case the request or the ACK was lost on the radio.
const List<int> joinResendAtMs = [0, 6000, 15000];

/// Each resend waits up to this much longer, at random, so guests who scanned
/// the code together do not all ask again together.
const int joinResendSpreadMs = 1500;
