/// Process-local monotonic time, shared by rendering and network scheduling.
/// Calendar timestamps remain separate (analytics and scheduled event dates).
class SessionClock {
  static final Stopwatch _watch = Stopwatch()..start();
  static int get nowMs => _watch.elapsedMilliseconds;
}
