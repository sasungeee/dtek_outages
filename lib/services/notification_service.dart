import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

import '../models/schedule.dart';
import 'schedule_intervals.dart';

class NotificationService {
  static final NotificationService _instance = NotificationService._();
  factory NotificationService() => _instance;
  NotificationService._();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  static const int _firstReminderId = 2000;
  static const int _lastReminderId = 2099;

  bool _initialized = false;

  Future<void> init() async {
    if (_initialized) return;

    tz.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation('Europe/Kyiv'));

    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    const ios = DarwinInitializationSettings();
    const settings = InitializationSettings(android: android, iOS: ios);

    await _plugin.initialize(settings);
    await _plugin
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.requestNotificationsPermission();

    _initialized = true;
  }

  Future<void> cancelOutageReminders() async {
    await init();
    for (var id = _firstReminderId; id <= _lastReminderId; id++) {
      await _plugin.cancel(id);
    }
  }

  Future<void> scheduleOutageReminders({
    required String addressName,
    required DaySchedule today,
    required DaySchedule tomorrow,
  }) async {
    await init();
    await cancelOutageReminders();

    final now = DateTime.now();
    final outageStarts = findOutageStarts([today, tomorrow]);
    final reminders = outageStarts
        .map((interval) => interval.start.subtract(const Duration(minutes: 15)))
        .where((time) => time.isAfter(now))
        .toSet()
        .toList()
      ..sort();

    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    var scheduleMode = AndroidScheduleMode.exactAllowWhileIdle;

    try {
      var canScheduleExact =
          await android?.canScheduleExactNotifications() ?? true;
      if (!canScheduleExact) {
        await android?.requestExactAlarmsPermission();
        canScheduleExact =
            await android?.canScheduleExactNotifications() ?? false;
      }
      if (!canScheduleExact) {
        scheduleMode = AndroidScheduleMode.inexactAllowWhileIdle;
      }
    } catch (_) {
      scheduleMode = AndroidScheduleMode.inexactAllowWhileIdle;
    }

    final count = reminders.length
        .clamp(0, _lastReminderId - _firstReminderId + 1)
        .toInt();
    for (var i = 0; i < count; i++) {
      final when = reminders[i];
      final interval = outageStarts.firstWhere(
        (item) => item.start.subtract(const Duration(minutes: 15)).isAtSameMomentAs(when),
      );
      final isPossible = interval.state == ScheduleSegmentState.possible;

      await _plugin.zonedSchedule(
        _firstReminderId + i,
        isPossible ? 'Можливе відключення' : 'Скоро вимкнуть світло',
        'Через 15 хвилин ${isPossible ? 'можливе' : 'заплановане'} відключення за адресою $addressName.',
        tz.TZDateTime.from(when, tz.local),
        const NotificationDetails(
          android: AndroidNotificationDetails(
            'outage_reminders',
            'Нагадування про відключення',
            channelDescription: 'Сповіщення за 15 хвилин до відключення',
            importance: Importance.high,
            priority: Priority.high,
            icon: '@mipmap/ic_launcher',
          ),
          iOS: DarwinNotificationDetails(),
        ),
        androidScheduleMode: scheduleMode,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
      );
    }
  }
}
