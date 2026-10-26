import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

import '../models/schedule.dart';

class NotificationService {
  static final NotificationService _instance = NotificationService._();
  factory NotificationService() => _instance;
  NotificationService._();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  bool _initialized = false;

  Future<void> init() async {
    if (_initialized) return;

    tz.initializeTimeZones();
    // Фіксуємо часовий пояс України (для більшості користувачів)
    tz.setLocalLocation(tz.getLocation('Europe/Kyiv'));

    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    const ios = DarwinInitializationSettings();
    const settings = InitializationSettings(android: android, iOS: ios);

    await _plugin.initialize(settings);

    // Запит дозволу на Android 13+
    await _plugin
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.requestNotificationsPermission();

    _initialized = true;
  }

  Future<void> scheduleOutageReminders({
    required String addressName,
    required DaySchedule today,
    required DaySchedule tomorrow,
  }) async {
    await init();
    await _plugin.cancelAll(); // очищаємо старі

    final now = DateTime.now();
    final candidates = <DateTime>[];

    void collect(DaySchedule day) {
      if (!day.isAvailable) return;
      for (final slot in day.slots) {
        if (!slot.status.hasOutage && !slot.status.mayHaveOutage) continue;

        final parts = slot.start.split(':');
        final hour = int.parse(parts[0]);
        final minute = int.parse(parts[1]);

        final start = DateTime(
          day.date.year,
          day.date.month,
          day.date.day,
          hour,
          minute,
        );
        final remindAt = start.subtract(const Duration(minutes: 15));

        if (remindAt.isAfter(now)) {
          candidates.add(remindAt);
        }
      }
    }

    collect(today);
    collect(tomorrow);

    candidates.sort();
    final toSchedule = candidates.take(5).toList(); // максимум 5 нагадувань

    for (var i = 0; i < toSchedule.length; i++) {
      final when = toSchedule[i];
      await _plugin.zonedSchedule(
        i + 1,
        'Скоро відключення',
        'Через 15 хвилин можливе/буде відключення світла ($addressName)',
        tz.TZDateTime.from(when, tz.local),
        NotificationDetails(
          android: AndroidNotificationDetails(
            'outage_reminders',
            'Нагадування про відключення',
            channelDescription: 'Сповіщення за 15 хвилин до відключення',
            importance: Importance.high,
            priority: Priority.high,
            icon: '@mipmap/ic_launcher',
          ),
          iOS: const DarwinNotificationDetails(),
        ),
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
      );
    }
  }
}
