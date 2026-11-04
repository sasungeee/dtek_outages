/// Status of a one-hour DTEK schedule slot.
enum SlotStatus {
  yes,
  no,
  maybe,
  first,
  second,
  mfirst,
  msecond,
  unknown;

  /// DTEK sometimes returns values with extra whitespace or formatting.
  /// Normalize those values before mapping them so valid half-hour states
  /// are not silently rendered as unknown (dark) slots.
  static SlotStatus fromString(String? value) {
    if (value == null) return SlotStatus.unknown;

    final raw = value.trim().toLowerCase();
    final normalized = raw.replaceAll(RegExp(r'[^a-zа-яіїєґ0-9]'), '');
    if (normalized.isEmpty || normalized == '?' || normalized == 'null') {
      return SlotStatus.unknown;
    }

    // Check the more specific values before the generic ones.
    if (normalized == 'mfirst' ||
        (normalized.contains('first') &&
            (normalized.contains('maybe') || normalized.contains('possible'))) ||
        normalized.contains('maybefirst') ||
        normalized.contains('possiblefirst') ||
        normalized.contains('mfirsthalf') ||
        normalized.contains('firsthalfmaybe') ||
        normalized.contains('first30maybe')) {
      return SlotStatus.mfirst;
    }
    if (normalized == 'msecond' ||
        (normalized.contains('second') &&
            (normalized.contains('maybe') || normalized.contains('possible'))) ||
        normalized.contains('maybesecond') ||
        normalized.contains('possiblesecond') ||
        normalized.contains('msecondhalf') ||
        normalized.contains('secondhalfmaybe') ||
        normalized.contains('second30maybe')) {
      return SlotStatus.msecond;
    }
    if (normalized == 'first' ||
        normalized == 'firsthalf' ||
        normalized == 'offfirsthalf' ||
        normalized == 'outagefirsthalf' ||
        normalized == 'first30' ||
        normalized == 'firsthalfoutage' ||
        normalized.endsWith('statusfirst')) {
      return SlotStatus.first;
    }
    if (normalized == 'second' ||
        normalized == 'secondhalf' ||
        normalized == 'offsecondhalf' ||
        normalized == 'outagesecondhalf' ||
        normalized == 'second30' ||
        normalized == 'secondhalfoutage' ||
        normalized.endsWith('statussecond')) {
      return SlotStatus.second;
    }
    if (normalized == 'yes' ||
        normalized == 'light' ||
        normalized == 'on' ||
        normalized == 'poweron') {
      return SlotStatus.yes;
    }
    if (normalized == 'no' ||
        normalized == 'off' ||
        normalized == 'outage' ||
        normalized == 'poweroff') {
      return SlotStatus.no;
    }
    if (normalized == 'maybe' ||
        normalized == 'possible' ||
        normalized == 'potential') {
      return SlotStatus.maybe;
    }

    // DTEK may return a decorated key instead of the bare time_type value.
    // Recognize half-hour markers even when the API adds words such as
    // `outage`, `half`, `30min`, or localized descriptions.
    final isPossible = normalized.contains('maybe') ||
        normalized.contains('possible') ||
        normalized.contains('можлив') ||
        normalized.contains('може');
    final firstHalf = normalized.contains('first') ||
        normalized.contains('перш') ||
        normalized.contains('half1') ||
        normalized.contains('1half') ||
        normalized.contains('first30');
    final secondHalf = normalized.contains('second') ||
        normalized.contains('друг') ||
        normalized.contains('half2') ||
        normalized.contains('2half') ||
        normalized.contains('second30');

    if (firstHalf && isPossible) return SlotStatus.mfirst;
    if (secondHalf && isPossible) return SlotStatus.msecond;
    if (firstHalf) return SlotStatus.first;
    if (secondHalf) return SlotStatus.second;
    if (normalized.startsWith('slotstatus')) {
      return fromString(normalized.substring('slotstatus'.length));
    }

    return SlotStatus.unknown;
  }

  String get label {
    switch (this) {
      case SlotStatus.yes:
        return 'Світло є';
      case SlotStatus.no:
        return 'Світла немає';
      case SlotStatus.maybe:
        return 'Можливе відключення';
      case SlotStatus.first:
        return 'Світла не буде перші 30 хв.';
      case SlotStatus.second:
        return 'Світла не буде другі 30 хв.';
      case SlotStatus.mfirst:
        return 'Світла можливо не буде перші 30 хв.';
      case SlotStatus.msecond:
        return 'Світла можливо не буде другі 30 хв.';
      case SlotStatus.unknown:
        return 'Невідомо';
    }
  }

  /// True if electricity is guaranteed (white on the DTEK site).
  bool get hasLight => this == SlotStatus.yes;

  /// True if there is a definite or partial outage.
  bool get hasOutage =>
      this == SlotStatus.no ||
      this == SlotStatus.first ||
      this == SlotStatus.second;

  /// Possible outage (grey-ish on the DTEK site).
  bool get mayHaveOutage =>
      hasOutage ||
      this == SlotStatus.maybe ||
      this == SlotStatus.mfirst ||
      this == SlotStatus.msecond;
}

class TimeSlot {
  final int index;
  final String label;
  final String start;
  final String end;
  final SlotStatus status;

  const TimeSlot({
    required this.index,
    required this.label,
    required this.start,
    required this.end,
    required this.status,
  });
}

class DaySchedule {
  final DateTime date;
  final bool isToday;
  final bool isTomorrow;
  final bool isAvailable;
  final String? emptyMessage;
  final List<TimeSlot> slots;
  final String? updatedAt;

  const DaySchedule({
    required this.date,
    required this.isToday,
    required this.isTomorrow,
    required this.isAvailable,
    this.emptyMessage,
    this.slots = const [],
    this.updatedAt,
  });
}

class OutageReason {
  final String message;
  final String? updateTimestamp;
  final bool isActiveOutage;
  final String? cause;
  final String? startDate;
  final String? endDate;
  final bool isMultiGroup;
  final List<String> groups;

  const OutageReason({
    required this.message,
    this.updateTimestamp,
    this.isActiveOutage = false,
    this.cause,
    this.startDate,
    this.endDate,
    this.isMultiGroup = false,
    this.groups = const [],
  });
}

class AddressScheduleResult {
  final OutageReason reason;
  final DaySchedule today;
  final DaySchedule tomorrow;
  final String? primaryGroup;
  final List<String> groups;
  final String? updateTimestamp;

  const AddressScheduleResult({
    required this.reason,
    required this.today,
    required this.tomorrow,
    this.primaryGroup,
    this.groups = const [],
    this.updateTimestamp,
  });
}
