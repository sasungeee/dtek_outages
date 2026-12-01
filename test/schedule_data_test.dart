import 'package:dio/dio.dart';
import 'package:dtek_outages/models/address.dart';
import 'package:dtek_outages/models/schedule.dart';
import 'package:dtek_outages/services/dtek_api_service.dart';
import 'package:dtek_outages/services/kyiv_time.dart';
import 'package:dtek_outages/services/schedule_intervals.dart';
import 'package:dtek_outages/services/schedule_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/timezone.dart' as tz;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('shared refresh completes and a later refresh can start', () async {
    const channel = MethodChannel('ua.dtek.dtek_outages/schedules');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var publications = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'publish');
      publications++;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final schedules = ScheduleService.withApi(_apiWithFact({}));
    final address = SavedAddress(city: 'Дніпро', street: 'Тест', house: '1');

    final first = schedules.refresh(address);
    expect(schedules.refresh(address), same(first));
    final result = await first.timeout(const Duration(seconds: 2));
    expect(result.primaryGroup, 'GPV1.1');
    expect(publications, 1);

    await schedules.refresh(address).timeout(const Duration(seconds: 2));
    expect(publications, 2);
  });

  test('stale fact dates never become today or tomorrow', () async {
    final now = tz.TZDateTime.now(kyiv);
    final yesterday = tz.TZDateTime(kyiv, now.year, now.month, now.day - 1);
    final today = tz.TZDateTime(kyiv, now.year, now.month, now.day);
    final api = _apiWithFact({
      _timestamp(yesterday): {
        'GPV1.1': {'1': 'no'},
      },
      _timestamp(today): {
        'GPV1.1': {'1': 'second'},
      },
    }, todayMarker: _timestamp(yesterday));

    final result = await api.fetchSchedule(
      city: 'Дніпро',
      street: 'Тест',
      house: '1',
    );

    expect(result.today.slots.single.status, SlotStatus.second);
    expect(result.tomorrow.slots, isEmpty);
  });

  test('tomorrow is read independently from the today marker', () async {
    final now = tz.TZDateTime.now(kyiv);
    final tomorrow = tz.TZDateTime(kyiv, now.year, now.month, now.day + 1);
    final api = _apiWithFact({
      _timestamp(tomorrow): {
        'GPV1.1': {'1': 'yes'},
      },
    });

    final result = await api.fetchSchedule(
      city: 'Дніпро',
      street: 'Тест',
      house: '1',
    );

    expect(result.today.slots, isEmpty);
    expect(result.tomorrow.slots.single.status, SlotStatus.yes);
  });

  test('splits half-hours in Kyiv time and ends the last slot at midnight', () {
    final day = DaySchedule(
      date: DateTime.utc(2026, 3, 29),
      isToday: true,
      isTomorrow: false,
      isAvailable: true,
      slots: const [
        TimeSlot(
          index: 23,
          label: '',
          start: '22:00',
          end: '23:00',
          status: SlotStatus.yes,
        ),
        TimeSlot(
          index: 24,
          label: '',
          start: '23:00',
          end: '00:00',
          status: SlotStatus.second,
        ),
      ],
    );

    final intervals = buildScheduleIntervals(day);
    expect(intervals.map((part) => part.state), [
      ScheduleSegmentState.light,
      ScheduleSegmentState.outage,
    ]);
    expect(intervals.first.start.toUtc(), DateTime.utc(2026, 3, 29, 19));
    expect(intervals.last.start.toUtc(), DateTime.utc(2026, 3, 29, 20, 30));
    expect(intervals.last.end.toUtc(), DateTime.utc(2026, 3, 29, 21));
  });
}

String _timestamp(DateTime date) =>
    (date.millisecondsSinceEpoch ~/ 1000).toString();

DtekApiService _apiWithFact(Map<String, Object> days, {String? todayMarker}) {
  final dio = Dio(BaseOptions(baseUrl: 'https://example.test'));
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (request, handler) {
        handler.resolve(
          Response<Object>(
            requestOptions: request,
            statusCode: 200,
            data: request.method == 'GET'
                ? '<meta name="csrf-token" content="test">'
                : {
                    'result': true,
                    'data': {
                      '1': {
                        'sub_type_reason': ['GPV1.1'],
                      },
                    },
                    'fact': {'data': days, 'today': todayMarker},
                    'preset': {
                      'time_zone': {
                        '1': ['00:00–01:00', '00:00', '01:00'],
                      },
                    },
                  },
          ),
        );
      },
    ),
  );
  return DtekApiService(dio: dio);
}
