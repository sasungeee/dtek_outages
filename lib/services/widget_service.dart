import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:home_widget/home_widget.dart';

import '../models/address.dart';
import '../models/schedule.dart';
import 'schedule_intervals.dart';

class OutageWidgetService {
  static const androidWidgetName = 'OutageWidgetProvider';

  static Future<void> updatePinnedSchedule({
    required SavedAddress address,
    required DaySchedule today,
    required DaySchedule tomorrow,
  }) async {
    final addressLabel = '${address.shortName} · ${address.city}';
    final intervals = [
      ...buildScheduleIntervals(today),
      ...buildScheduleIntervals(tomorrow),
    ]..sort((a, b) => a.start.compareTo(b.start));

    // DTEK sometimes temporarily returns no fact schedule even though the
    // previously fetched schedule is still valid. Keep the last good widget
    // cache for the same pinned address instead of replacing it with [].
    if (intervals.isEmpty) {
      final previousAddress =
          await HomeWidget.getWidgetData<String>('widget_address');
      final previousJson =
          await HomeWidget.getWidgetData<String>('widget_segments_json');
      if (previousAddress == addressLabel &&
          previousJson != null &&
          previousJson != '[]') {
        await HomeWidget.updateWidget(androidName: androidWidgetName);
        return;
      }
    }

    final now = DateTime.now();
    final json = jsonEncode(intervals
        .map((interval) => {
              'start': interval.start.millisecondsSinceEpoch,
              'end': interval.end.millisecondsSinceEpoch,
              'state': interval.state.storageValue,
            })
        .toList());

    await HomeWidget.saveWidgetData<String>('widget_address', addressLabel);
    await HomeWidget.saveWidgetData<String>('widget_segments_json', json);
    await HomeWidget.saveWidgetData<String>(
      'widget_today_available',
      (today.isAvailable || today.slots.isNotEmpty).toString(),
    );
    await HomeWidget.saveWidgetData<String>(
      'widget_tomorrow_available',
      (tomorrow.isAvailable || tomorrow.slots.isNotEmpty).toString(),
    );
    await HomeWidget.saveWidgetData<String>(
      'widget_updated_at',
      DateTime.now().toIso8601String(),
    );

    await HomeWidget.updateWidget(androidName: androidWidgetName);
    await HomeWidget.cancelScheduledWidgetUpdates(
      androidName: androidWidgetName,
    );

    // Update on both starts and ends. End points are included explicitly so
    // the widget still advances if the source has a gap between two slots.
    final updateTimes = intervals
        .expand((interval) => [interval.start, interval.end])
        .where((time) => time.isAfter(now))
        .toSet()
        .toList()
      ..sort();

    if (updateTimes.isNotEmpty) {
      try {
        await HomeWidget.scheduleWidgetUpdates(
          updateTimes,
          androidName: androidWidgetName,
        );
      } catch (error, stack) {
        debugPrint('Не вдалося запланувати оновлення віджета: $error\n$stack');
      }
    }
  }

  static Future<void> clear() async {
    await HomeWidget.saveWidgetData<String>('widget_address', null);
    await HomeWidget.saveWidgetData<String>('widget_segments_json', '[]');
    await HomeWidget.saveWidgetData<String>('widget_today_available', 'false');
    await HomeWidget.saveWidgetData<String>('widget_tomorrow_available', 'false');
    await HomeWidget.saveWidgetData<String>('widget_updated_at', null);
    await HomeWidget.cancelScheduledWidgetUpdates(
      androidName: androidWidgetName,
    );
    await HomeWidget.updateWidget(androidName: androidWidgetName);
  }
}
