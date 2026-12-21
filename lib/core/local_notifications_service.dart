import 'dart:async';
import 'dart:io' show Platform;
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;
import 'logger.dart';

/// Localized copy needed to schedule Crowd's local reminder notifications.
class ReminderCopy {
  const ReminderCopy({
    required this.title,
    required this.bodies,
    required this.channelName,
    required this.channelDescription,
  });

  final String title;
  final List<String> bodies;
  final String channelName;
  final String channelDescription;
}

/// Minimalistic, zero-Firebase local notifications service.
///
/// - Schedules a repeating daily 19:00 local-time reminder rotating through
///   Crowd's short copy per day of week.
/// - Strictly separates Android (`crowd_reminders` channel, `POST_NOTIFICATIONS`)
///   and iOS (`alert: true, sound: true, badge: false`, no APNs).
/// - Suppresses all reminders while Stage Mode is active and restores the
///   schedule on exit.
class LocalNotificationsService {
  LocalNotificationsService._();

  static final LocalNotificationsService instance =
      LocalNotificationsService._();

  static const String androidChannelId = 'crowd_reminders';
  static const String homePayload = 'home';
  static const int dailyHour = 19;
  static const int dailyMinute = 0;
  static const int _weekdayBaseId = 1900; // 1901..1907 (Mon..Sun)
  static const int _testNotificationId = 1999;

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  bool _initialized = false;
  bool _tzInitialized = false;
  bool _inStageMode = false;
  bool _pendingOpenHome = false;
  ReminderCopy? _lastCopy;
  void Function()? _onOpenHome;

  bool get isInStageMode => _inStageMode;

  /// Registers the handler called when a user taps a Crowd notification.
  /// If the app was cold-launched from a notification before the navigator
  /// attached, the callback fires immediately.
  void setOnOpenHome(void Function()? callback) {
    _onOpenHome = callback;
    if (callback != null && _pendingOpenHome) {
      _pendingOpenHome = false;
      callback();
    }
  }

  /// Pure helper: picks the rotating reminder body for a given ISO weekday
  /// (`DateTime.monday` = 1 .. `DateTime.sunday` = 7).
  @visibleForTesting
  static String messageForWeekday(int weekday, List<String> bodies) {
    if (bodies.isEmpty) return '';
    final index = ((weekday - 1) % bodies.length + bodies.length) % bodies.length;
    return bodies[index];
  }

  /// Pure helper: computes the next local [tz.TZDateTime] matching [weekday]
  /// at [hour]:[minute] strictly after [now].
  @visibleForTesting
  static tz.TZDateTime nextWeekdayTime(
    tz.TZDateTime now, {
    required int weekday,
    int hour = dailyHour,
    int minute = dailyMinute,
  }) {
    var candidate = tz.TZDateTime(
      now.location,
      now.year,
      now.month,
      now.day,
      hour,
      minute,
    );
    var daysToAdd = (weekday - candidate.weekday) % 7;
    if (daysToAdd < 0) daysToAdd += 7;
    if (daysToAdd > 0) {
      candidate = candidate.add(Duration(days: daysToAdd));
    }
    if (!candidate.isAfter(now)) {
      candidate = candidate.add(const Duration(days: 7));
    }
    return candidate;
  }

  /// Initializes timezone database and sets `tz.local` from the device offset.
  @visibleForTesting
  void ensureTimeZonesInitialized({DateTime? now}) {
    if (!_tzInitialized) {
      tz_data.initializeTimeZones();
      _tzInitialized = true;
    }
    final reference = now ?? DateTime.now();
    final targetOffset = reference.timeZoneOffset;
    tz.Location? matched;
    for (final loc in tz.timeZoneDatabase.locations.values) {
      if (loc.currentTimeZone.offset == targetOffset) {
        matched = loc;
        break;
      }
    }
    tz.setLocalLocation(matched ?? tz.UTC);
  }

  Future<void> init() async {
    if (_initialized) return;
    if (!Platform.isAndroid && !Platform.isIOS) return;

    try {
      ensureTimeZonesInitialized();

      final InitializationSettings settings;
      if (Platform.isAndroid) {
        settings = const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/launcher_icon'),
        );
      } else {
        settings = const InitializationSettings(
          iOS: DarwinInitializationSettings(
            requestAlertPermission: false,
            requestSoundPermission: false,
            requestBadgePermission: false,
          ),
        );
      }

      await _plugin.initialize(
        settings: settings,
        onDidReceiveNotificationResponse: _handleNotificationResponse,
      );

      final launchDetails = await _plugin.getNotificationAppLaunchDetails();
      if (launchDetails?.didNotificationLaunchApp == true &&
          launchDetails?.notificationResponse?.payload == homePayload) {
        _dispatchOpenHome();
      }

      _initialized = true;
    } catch (e) {
      AppLogger.w('Notifications', 'Init skipped: $e');
    }
  }

  void _handleNotificationResponse(NotificationResponse response) {
    if (response.payload == homePayload || response.payload == null) {
      _dispatchOpenHome();
    }
  }

  void _dispatchOpenHome() {
    final cb = _onOpenHome;
    if (cb != null) {
      cb();
    } else {
      _pendingOpenHome = true;
    }
  }

  /// Requests platform-scoped local notification permission.
  Future<bool> requestPermission() async {
    if (!_initialized) await init();
    if (!_initialized) return false;

    try {
      if (Platform.isAndroid) {
        final android = _plugin.resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
        return await android?.requestNotificationsPermission() ?? true;
      }
      if (Platform.isIOS) {
        final ios = _plugin.resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin>();
        return await ios?.requestPermissions(
              alert: true,
              sound: true,
              badge: false,
            ) ??
            false;
      }
    } catch (e) {
      AppLogger.w('Notifications', 'Permission request failed: $e');
    }
    return false;
  }

  NotificationDetails _buildDetails(ReminderCopy copy) {
    if (Platform.isAndroid) {
      return NotificationDetails(
        android: AndroidNotificationDetails(
          androidChannelId,
          copy.channelName,
          channelDescription: copy.channelDescription,
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
        ),
      );
    }
    return const NotificationDetails(
      iOS: DarwinNotificationDetails(
        presentAlert: true,
        presentBanner: true,
        presentList: true,
        presentSound: true,
        presentBadge: false,
      ),
    );
  }

  /// Schedules repeating daily 19:00 local-time reminders (rotating by weekday).
  /// Never schedules while Stage Mode is active.
  Future<void> scheduleDailyReminders(
    ReminderCopy copy, {
    bool requestPermissionIfNeeded = false,
  }) async {
    _lastCopy = copy;
    if (_inStageMode) return;
    if (!Platform.isAndroid && !Platform.isIOS) return;

    if (!_initialized) await init();
    if (!_initialized) return;

    if (requestPermissionIfNeeded) {
      final granted = await requestPermission();
      if (!granted) return;
    }

    try {
      ensureTimeZonesInitialized();
      final now = tz.TZDateTime.now(tz.local);
      final details = _buildDetails(copy);

      for (var weekday = DateTime.monday; weekday <= DateTime.sunday; weekday++) {
        final scheduled = nextWeekdayTime(now, weekday: weekday);
        final body = messageForWeekday(weekday, copy.bodies);
        await _plugin.zonedSchedule(
          id: _weekdayBaseId + weekday,
          title: copy.title,
          body: body,
          scheduledDate: scheduled,
          notificationDetails: details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
          payload: homePayload,
        );
      }
    } catch (e) {
      AppLogger.w('Notifications', 'Failed to schedule daily reminders: $e');
    }
  }

  /// Debug/test helper: schedules one local notification 10 seconds from now.
  Future<bool> scheduleTestNotificationIn10Seconds(ReminderCopy copy) async {
    if (_inStageMode) return false;
    if (!Platform.isAndroid && !Platform.isIOS) return false;

    if (!_initialized) await init();
    if (!_initialized) return false;

    final granted = await requestPermission();
    if (!granted) return false;

    try {
      ensureTimeZonesInitialized();
      final now = tz.TZDateTime.now(tz.local);
      final scheduled = now.add(const Duration(seconds: 10));
      final body = messageForWeekday(now.weekday, copy.bodies);
      await _plugin.zonedSchedule(
        id: _testNotificationId,
        title: copy.title,
        body: body,
        scheduledDate: scheduled,
        notificationDetails: _buildDetails(copy),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: homePayload,
      );
      return true;
    } catch (e) {
      AppLogger.w('Notifications', 'Test notification failed: $e');
      return false;
    }
  }

  /// Suppresses all pending reminder notifications while Stage Mode is active.
  Future<void> enterStageMode() async {
    _inStageMode = true;
    if (!_initialized) return;
    try {
      for (var weekday = DateTime.monday; weekday <= DateTime.sunday; weekday++) {
        await _plugin.cancel(id: _weekdayBaseId + weekday);
      }
      await _plugin.cancel(id: _testNotificationId);
    } catch (e) {
      AppLogger.w('Notifications', 'Cancel for Stage Mode failed: $e');
    }
  }

  /// Re-enables daily 19:00 reminders after leaving Stage Mode.
  Future<void> exitStageMode() async {
    _inStageMode = false;
    final copy = _lastCopy;
    if (copy != null) {
      await scheduleDailyReminders(copy);
    }
  }

  @visibleForTesting
  void resetForTest() {
    _inStageMode = false;
    _pendingOpenHome = false;
    _lastCopy = null;
    _onOpenHome = null;
  }
}
