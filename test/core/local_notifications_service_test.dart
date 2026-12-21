import 'package:crowd/core/local_notifications_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/timezone.dart' as tz;

void main() {
  setUp(() {
    LocalNotificationsService.instance.resetForTest();
    LocalNotificationsService.instance.ensureTimeZonesInitialized(
      now: DateTime.utc(2026, 12, 21, 12, 0),
    );
  });

  tearDown(() {
    LocalNotificationsService.instance.resetForTest();
  });

  group('LocalNotificationsService', () {
    test('rotates through the 3 reminder messages by weekday', () {
      const bodies = [
        'Tonight’s crowd needs a light.',
        'One beat. Every light.',
        'Going out tonight? Bring the lights.',
      ];

      expect(
        LocalNotificationsService.messageForWeekday(DateTime.monday, bodies),
        bodies[0],
      );
      expect(
        LocalNotificationsService.messageForWeekday(DateTime.tuesday, bodies),
        bodies[1],
      );
      expect(
        LocalNotificationsService.messageForWeekday(DateTime.wednesday, bodies),
        bodies[2],
      );
      expect(
        LocalNotificationsService.messageForWeekday(DateTime.thursday, bodies),
        bodies[0],
      );
      expect(
        LocalNotificationsService.messageForWeekday(DateTime.sunday, bodies),
        bodies[0],
      );
    });

    test('nextWeekdayTime schedules same day at 19:00 when before 19:00', () {
      final loc = tz.UTC;
      // 2026-12-21 is a Monday.
      final now = tz.TZDateTime(loc, 2026, 12, 21, 14, 30);
      final scheduled = LocalNotificationsService.nextWeekdayTime(
        now,
        weekday: DateTime.monday,
      );
      expect(scheduled, tz.TZDateTime(loc, 2026, 12, 21, 19, 0));
    });

    test('nextWeekdayTime rolls to next week when already at or past 19:00', () {
      final loc = tz.UTC;
      final now = tz.TZDateTime(loc, 2026, 12, 21, 19, 0);
      final scheduled = LocalNotificationsService.nextWeekdayTime(
        now,
        weekday: DateTime.monday,
      );
      expect(scheduled, tz.TZDateTime(loc, 2026, 12, 28, 19, 0));
    });

    test('ensureTimeZonesInitialized matches local UTC offset', () {
      final now = DateTime.now();
      LocalNotificationsService.instance.ensureTimeZonesInitialized(now: now);
      expect(tz.local.currentTimeZone.offset, now.timeZoneOffset);
    });

    test('enterStageMode / exitStageMode toggles suppression state', () async {
      final svc = LocalNotificationsService.instance;
      expect(svc.isInStageMode, isFalse);
      await svc.enterStageMode();
      expect(svc.isInStageMode, isTrue);
      await svc.exitStageMode();
      expect(svc.isInStageMode, isFalse);
    });
  });
}
