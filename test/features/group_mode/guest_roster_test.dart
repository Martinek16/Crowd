// GuestRoster / JoinRateLimiter / resend schedule (issue-12 batch 2).
// Pure Dart, injected time.
import 'package:crowd/features/group_mode/group_repository.dart';
import 'package:crowd/features/group_mode/guest_roster.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('GuestRoster', () {
    late GuestRoster r;
    setUp(() => r = GuestRoster());

    test('accept counts a guest once; a rejoin does not double count', () {
      expect(r.accept('A', 0), isTrue);
      expect(r.accept('A', 10), isFalse);
      expect(r.memberCount, 2);
    });

    test('prunes after 45 s of silence, not at exactly 45 s', () {
      r.accept('A', 0);
      r.accept('B', 20000);
      expect(r.prune(45000), isEmpty);
      expect(r.prune(45001), ['A']);
      expect(r.memberCount, 2, reason: 'host + B');
      expect(r.isAccepted('A'), isFalse);
      expect(r.isKnown('A'), isTrue, reason: 'known for the whole session');
    });

    test('a heartbeat keeps an accepted guest alive', () {
      r.accept('A', 0);
      expect(r.heartbeat('A', 40000), isFalse);
      expect(r.prune(80000), isEmpty);
      expect(r.prune(85001), ['A']);
    });

    test('a known heartbeat re-accepts a pruned guest exactly once', () {
      r.accept('A', 0);
      r.prune(50000);
      expect(r.memberCount, 1);
      expect(r.heartbeat('A', 51000), isTrue);
      expect(r.heartbeat('A', 52000), isFalse);
      expect(r.accept('A', 53000), isFalse, reason: 'a rejoin after it');
      expect(r.memberCount, 2);
    });

    test('an unknown heartbeat is ignored', () {
      expect(r.heartbeat('X', 0), isFalse);
      expect(r.memberCount, 1);
      expect(r.isKnown('X'), isFalse);
      expect(r.prune(100000), isEmpty);
    });

    test('a re-accept by heartbeat respects maxGuests', () {
      r.accept('A', 0);
      r.prune(50000);
      r.accept('B', 50000);
      expect(r.heartbeat('A', 51000, maxGuests: 1), isFalse);
      expect(r.memberCount, 2);
      expect(r.heartbeat('A', 51000, maxGuests: 2), isTrue);
    });

    test('reset forgets known guests', () {
      r.accept('A', 0);
      r.reset();
      expect(r.memberCount, 1);
      expect(r.isKnown('A'), isFalse);
      expect(r.heartbeat('A', 1), isFalse);
    });

    test('known set is bounded; the oldest is forgotten first', () {
      for (var i = 0; i < GuestRoster.maxKnown + 1; i++) {
        r.accept('s$i', 0);
      }
      expect(r.isKnown('s0'), isFalse);
      expect(r.isKnown('s1'), isTrue);
    });
  });

  group('JoinRateLimiter', () {
    test('5 per 60 s per source; the window slides', () {
      final l = JoinRateLimiter();
      for (var i = 0; i < 5; i++) {
        expect(l.tryAttempt('A', i * 1000), isTrue);
      }
      expect(l.tryAttempt('A', 5000), isFalse);
      expect(l.tryAttempt('B', 5000), isTrue, reason: 'per source');
      expect(l.tryAttempt('A', 60000), isFalse, reason: 't=0 still inside');
      expect(l.tryAttempt('A', 60001), isTrue);
    });

    test('the source map is bounded', () {
      final l = JoinRateLimiter();
      for (var i = 0; i < 300; i++) {
        l.tryAttempt('s$i', 0);
      }
      expect(l.sourceCount, JoinRateLimiter.maxSources);
    });
  });

  group('JOIN resend schedule vs the host limit', () {
    // Guest taps Connect at each of [taps]; every tap runs the resend
    // schedule. Returns the times the guest actually sent. The host sees
    // every sent join (worst case: all arrive, all ACKs lost).
    List<int> run(List<int> taps, JoinRateLimiter host) {
      final guest = JoinRateLimiter();
      final sends = [
        for (final t in taps)
          for (final d in joinResendAtMs) t + d,
      ]..sort();
      final sent = <int>[];
      for (final t in sends) {
        if (!guest.tryAttempt('room', t)) continue;
        sent.add(t);
        expect(
          host.tryAttempt('guest', t),
          isTrue,
          reason: 'host dropped the join sent at $t ms',
        );
      }
      return sent;
    }

    test('schedule is 0, 6, 15 s, all inside the 30 s wait', () {
      expect(joinResendAtMs, [0, 6000, 15000]);
      expect(joinResendAtMs.every((t) => t < 30000), isTrue);
    });

    test('one tap: three joins, all accepted by the host', () {
      expect(run([0], JoinRateLimiter()), [0, 6000, 15000]);
    });

    test('retry tap at 31 s: the 6th join is withheld, never dropped', () {
      final host = JoinRateLimiter();
      expect(run([0, 31000], host), [0, 6000, 15000, 31000, 37000]);
    });

    test('a third tap after the window is served again', () {
      expect(
        run([0, 31000, 62000], JoinRateLimiter()),
        [0, 6000, 15000, 31000, 37000, 62000, 68000, 77000],
      );
    });
  });

  group('copies of one JOIN', () {
    test('same bytes, same phone, within a second: a copy', () {
      final l = JoinRateLimiter();
      expect(l.isCopy('192.168.1.7', [1, 2, 3], 0), isFalse);
      expect(l.isCopy('192.168.1.7', [1, 2, 3], 300), isTrue);
      expect(l.isCopy('192.168.1.8', [1, 2, 3], 300), isFalse);
      expect(l.isCopy('192.168.1.7', [1, 2, 4], 300), isFalse);
    });

    test('a real resend seconds later is not a copy', () {
      final l = JoinRateLimiter();
      expect(l.isCopy('192.168.1.7', [1], 0), isFalse);
      expect(l.isCopy('192.168.1.7', [1], 6000), isFalse);
    });

    test('a clock set back does not mute a phone for good', () {
      final l = JoinRateLimiter();
      expect(l.isCopy('192.168.1.7', [1], 5000000), isFalse);
      expect(l.isCopy('192.168.1.7', [1], 1000), isFalse);
    });

    test('many made-up sources stay bounded', () {
      final l = JoinRateLimiter();
      for (var i = 0; i < 5000; i++) {
        l.isCopy('src$i', [1], 0);
      }
      expect(l.isCopy('src0', [1], 1), isFalse, reason: 'evicted');
      expect(l.isCopy('src4999', [1], 1), isTrue);
    });
  });

  group('GroupRepository.parseFlag', () {
    test('on at >= 0.5, numeric or numeric string', () {
      expect(GroupRepository.parseFlag(1), isTrue);
      expect(GroupRepository.parseFlag(0.5), isTrue);
      expect(GroupRepository.parseFlag('1'), isTrue);
      expect(GroupRepository.parseFlag(' 0.75 '), isTrue);
    });

    test('off for below 0.5, missing, null and garbage', () {
      expect(GroupRepository.parseFlag(0), isFalse);
      expect(GroupRepository.parseFlag(0.49), isFalse);
      expect(GroupRepository.parseFlag('0'), isFalse);
      expect(GroupRepository.parseFlag(null), isFalse);
      expect(GroupRepository.parseFlag(''), isFalse);
      expect(GroupRepository.parseFlag('yes'), isFalse);
      expect(GroupRepository.parseFlag(true), isFalse);
      expect(GroupRepository.parseFlag(double.nan), isFalse);
      expect(GroupRepository.parseFlag(const {'v': 1}), isFalse);
    });
  });
}
