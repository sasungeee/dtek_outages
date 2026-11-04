import 'package:flutter/foundation.dart';

import '../models/address.dart';
import '../models/schedule.dart';
import 'dtek_api_service.dart';
import 'notification_service.dart';
import 'widget_service.dart';

class PinnedScheduleService {
  static final DtekApiService _api = DtekApiService();

  static Future<void> refresh(List<SavedAddress> addresses) async {
    SavedAddress? pinned;
    for (final address in addresses) {
      if (address.isPinned) {
        pinned = address;
        break;
      }
    }

    if (pinned == null) {
      try {
        await NotificationService().cancelOutageReminders();
      } catch (error, stack) {
        debugPrint('Не вдалося скасувати нагадування: $error\n$stack');
      }
      await OutageWidgetService.clear();
      return;
    }

    try {
      final result = await _api.fetchSchedule(
        city: pinned.city,
        street: pinned.street,
        house: pinned.house,
      );
      await publish(pinned, result);
    } catch (error, stack) {
      // Do not erase the last successfully cached schedule when DTEK is
      // temporarily unavailable or protected by its WAF.
      debugPrint('Не вдалося оновити закріплений графік: $error\n$stack');
    }
  }

  static Future<void> publish(
    SavedAddress address,
    AddressScheduleResult result,
  ) async {
    if (!address.isPinned) return;

    // Update the widget independently of notification scheduling. A denied
    // notification permission or an alarm-scheduling error must not prevent
    // the widget from receiving the schedule.
    try {
      await OutageWidgetService.updatePinnedSchedule(
        address: address,
        today: result.today,
        tomorrow: result.tomorrow,
      );
    } catch (error, stack) {
      debugPrint('Не вдалося оновити віджет: $error\n$stack');
    }

    // Do not cancel valid reminders when DTEK has not published either day.
    if (result.today.slots.isEmpty && result.tomorrow.slots.isEmpty) return;

    try {
      await NotificationService().scheduleOutageReminders(
        addressName: address.shortName,
        today: result.today,
        tomorrow: result.tomorrow,
      );
    } catch (error, stack) {
      debugPrint('Не вдалося запланувати нагадування: $error\n$stack');
    }
  }
}
