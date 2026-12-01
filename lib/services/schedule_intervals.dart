import 'package:timezone/timezone.dart' as tz;

import '../models/schedule.dart';
import 'kyiv_time.dart';

enum ScheduleSegmentState { light, outage, possible, unknown }

class ScheduleInterval {
  final DateTime start;
  final DateTime end;
  final ScheduleSegmentState state;

  const ScheduleInterval({
    required this.start,
    required this.end,
    required this.state,
  });
}

/// Expands DTEK's hourly slots into real intervals. FIRST/SECOND and
/// MFIRST/MSECOND are split into two equal halves instead of being treated
/// as a single differently-coloured hour.
List<ScheduleInterval> buildScheduleIntervals(DaySchedule day) {
  // Trust populated slots as the source of truth. Some DTEK responses mark
  // a day unavailable while still returning partial fact slots.
  if (day.slots.isEmpty) return const [];

  final intervals = <ScheduleInterval>[];

  DateTime parseTime(String value) {
    final parts = value.split(':');
    if (parts.length != 2) {
      throw FormatException('Некоректний час у графіку: $value');
    }
    return tz.TZDateTime(
      kyiv,
      day.date.year,
      day.date.month,
      day.date.day,
      int.parse(parts[0]),
      int.parse(parts[1]),
    );
  }

  void add(DateTime start, DateTime end, ScheduleSegmentState state) {
    if (end.isAfter(start)) {
      intervals.add(ScheduleInterval(start: start, end: end, state: state));
    }
  }

  for (final slot in day.slots) {
    final start = parseTime(slot.start);
    final end = slot.end == '00:00'
        ? tz.TZDateTime(kyiv, day.date.year, day.date.month, day.date.day + 1)
        : parseTime(slot.end);

    final duration = end.difference(start);
    final middle = start.add(
      Duration(milliseconds: duration.inMilliseconds ~/ 2),
    );

    switch (slot.status) {
      case SlotStatus.yes:
        add(start, end, ScheduleSegmentState.light);
        break;
      case SlotStatus.no:
        add(start, end, ScheduleSegmentState.outage);
        break;
      case SlotStatus.maybe:
        add(start, end, ScheduleSegmentState.possible);
        break;
      case SlotStatus.first:
        add(start, middle, ScheduleSegmentState.outage);
        add(middle, end, ScheduleSegmentState.light);
        break;
      case SlotStatus.second:
        add(start, middle, ScheduleSegmentState.light);
        add(middle, end, ScheduleSegmentState.outage);
        break;
      case SlotStatus.mfirst:
        add(start, middle, ScheduleSegmentState.possible);
        add(middle, end, ScheduleSegmentState.light);
        break;
      case SlotStatus.msecond:
        add(start, middle, ScheduleSegmentState.light);
        add(middle, end, ScheduleSegmentState.possible);
        break;
      case SlotStatus.unknown:
        add(start, end, ScheduleSegmentState.unknown);
        break;
    }
  }

  intervals.sort((a, b) => a.start.compareTo(b.start));
  final merged = <ScheduleInterval>[];
  for (final interval in intervals) {
    final previous = merged.lastOrNull;
    if (previous != null &&
        previous.state == interval.state &&
        previous.end.isAtSameMomentAs(interval.start)) {
      merged[merged.length - 1] = ScheduleInterval(
        start: previous.start,
        end: interval.end,
        state: interval.state,
      );
    } else {
      merged.add(interval);
    }
  }
  return merged;
}
