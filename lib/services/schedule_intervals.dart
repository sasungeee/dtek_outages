import '../models/schedule.dart';

enum ScheduleSegmentState { light, outage, possible, unknown }

extension ScheduleSegmentStateX on ScheduleSegmentState {
  bool get mayBeOutage =>
      this == ScheduleSegmentState.outage ||
      this == ScheduleSegmentState.possible;

  String get storageValue => switch (this) {
        ScheduleSegmentState.light => 'light',
        ScheduleSegmentState.outage => 'outage',
        ScheduleSegmentState.possible => 'possible',
        ScheduleSegmentState.unknown => 'unknown',
      };
}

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
    return DateTime(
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
    var end = parseTime(slot.end);
    if (!end.isAfter(start)) end = end.add(const Duration(days: 1));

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
  return intervals;
}

/// Returns the beginning of each continuous outage period, including
/// possible outages, without generating duplicate reminders for adjacent slots.
List<ScheduleInterval> findOutageStarts(Iterable<DaySchedule> days) {
  final intervals = days.expand(buildScheduleIntervals).toList()
    ..sort((a, b) => a.start.compareTo(b.start));

  final starts = <ScheduleInterval>[];
  ScheduleInterval? previous;
  for (final interval in intervals) {
    final isOutage = interval.state.mayBeOutage;
    final previousWasContiguousOutage = previous != null &&
        previous.state.mayBeOutage &&
        previous.end.isAtSameMomentAs(interval.start);
    if (isOutage && !previousWasContiguousOutage) starts.add(interval);
    previous = interval;
  }
  return starts;
}
