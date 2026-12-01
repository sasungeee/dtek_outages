import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/address.dart';
import '../models/schedule.dart';
import 'dtek_api_service.dart';
import 'schedule_intervals.dart';
import 'storage_service.dart';

class ScheduleService {
  ScheduleService._(this._api);

  @visibleForTesting
  ScheduleService.withApi(DtekApiService api) : this._(api);

  static final instance = ScheduleService._(DtekApiService());
  static const _platform = MethodChannel('ua.dtek.dtek_outages/schedules');
  static const _maxAttempts = 10;
  final DtekApiService _api;
  final _pending = <String, Future<AddressScheduleResult>>{};

  Future<AddressScheduleResult> refresh(SavedAddress address) {
    return _pending.putIfAbsent(
      address.id,
      () => _refresh(address).whenComplete(() {
        _pending.remove(address.id);
      }),
    );
  }

  Future<AddressScheduleResult> _refresh(SavedAddress address) async {
    final startedAt = DateTime.now();
    final result = await _api.fetchSchedule(
      city: address.city,
      street: address.street,
      house: address.house,
    );
    await publish(address, result, startedAt: startedAt);
    return result;
  }

  Future<void> publish(
    SavedAddress address,
    AddressScheduleResult result, {
    required DateTime startedAt,
  }) async {
    try {
      await _platform.invokeMethod<void>('publish', {
        'addressId': address.id,
        'startedAt': startedAt.millisecondsSinceEpoch,
        'days': [
          for (final day in [result.today, result.tomorrow])
            {
              'date': day.date.toIso8601String().substring(0, 10),
              'segments': [
                for (final interval in buildScheduleIntervals(day))
                  {
                    'start': interval.start.millisecondsSinceEpoch,
                    'end': interval.end.millisecondsSinceEpoch,
                    'state': interval.state.name,
                  },
              ],
            },
        ],
      });
    } on PlatformException catch (error, stack) {
      debugPrint('Не вдалося зберегти графік: $error\n$stack');
    }
  }

  Future<void> addressesChanged() async {
    await _platform.invokeMethod<void>('addressesChanged');
  }

  Future<void> refreshInBackground() async {
    var remaining = await StorageService().loadAddresses();
    for (var attempt = 1; remaining.isNotEmpty; attempt++) {
      final failed = <SavedAddress>[];
      // Keep the site's request rate bounded even when many addresses are saved.
      for (var offset = 0; offset < remaining.length; offset += 3) {
        await Future.wait(
          remaining.skip(offset).take(3).map((address) async {
            try {
              await refresh(address);
            } catch (error) {
              failed.add(address);
              debugPrint('ДТЕК: спроба $attempt — $error');
            }
          }),
        );
      }
      if (failed.isEmpty || attempt == _maxAttempts) return;
      remaining = failed;
      await Future<void>.delayed(Duration(seconds: (attempt * 5).clamp(5, 30)));
    }
  }

  static Future<void> runBackgroundJob() async {
    try {
      await instance.refreshInBackground();
    } finally {
      await _platform.invokeMethod<void>('finished');
    }
  }
}
