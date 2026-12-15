/// Calendar dates, kept apart from clock times on purpose.
///
/// An inspection record carries two dates and they are not the same kind of
/// thing:
///
/// * the **inspection date** is a calendar day the inspector asserts the work
///   was inspected on. It is an [InspectionDate]: a year, a month and a day,
///   with no time and no zone.
/// * the **recording time** is the instant the device clock said when the
///   inspection was filed. It is a `DateTime`, and only the save path sets it.
///
/// Mixing the two is how back-dating gets in, so they have different types.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

/// A calendar day. No time, no zone.
class InspectionDate implements Comparable<InspectionDate> {
  const InspectionDate(this.year, this.month, this.day);

  /// The calendar day [at] falls on, in [at]'s own zone.
  factory InspectionDate.from(DateTime at) =>
      InspectionDate(at.year, at.month, at.day);

  final int year;
  final int month;
  final int day;

  /// Parses `YYYY-MM-DD`. Returns null for anything else, including a
  /// well-formed string naming a day that does not exist (`2026-02-30`).
  static InspectionDate? parse(String? text) {
    if (text == null) return null;
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(text.trim());
    if (m == null) return null;
    final y = int.parse(m.group(1)!);
    final mo = int.parse(m.group(2)!);
    final d = int.parse(m.group(3)!);
    if (mo < 1 || mo > 12 || d < 1 || d > 31) return null;
    // Round-trip through DateTime so 31 April and 29 February in a common
    // year are rejected rather than silently rolled forward.
    final probe = DateTime(y, mo, d);
    if (probe.year != y || probe.month != mo || probe.day != d) return null;
    return InspectionDate(y, mo, d);
  }

  /// `YYYY-MM-DD`. The storage form.
  String get iso =>
      '$year-${month.toString().padLeft(2, '0')}-'
      '${day.toString().padLeft(2, '0')}';

  static const List<String> _months = <String>[
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  /// `10 Mar 2026`. What a person reads.
  String get label => '$day ${_months[month - 1]} $year';

  /// Whole days from this day to [other]; negative when [other] is earlier.
  ///
  /// Counted through `DateTime.utc` so a daylight-saving change inside the
  /// span cannot turn one day into 23 hours and round down.
  int daysUntil(InspectionDate other) {
    final a = DateTime.utc(year, month, day);
    final b = DateTime.utc(other.year, other.month, other.day);
    return b.difference(a).inDays;
  }

  @override
  int compareTo(InspectionDate other) {
    if (year != other.year) return year.compareTo(other.year);
    if (month != other.month) return month.compareTo(other.month);
    return day.compareTo(other.day);
  }

  bool isBefore(InspectionDate other) => compareTo(other) < 0;
  bool isAfter(InspectionDate other) => compareTo(other) > 0;

  @override
  bool operator ==(Object other) =>
      other is InspectionDate &&
      other.year == year &&
      other.month == month &&
      other.day == day;

  @override
  int get hashCode => Object.hash(year, month, day);

  @override
  String toString() => iso;
}

/// `09:14` from a clock time.
String clockLabel(DateTime at) =>
    '${at.hour.toString().padLeft(2, '0')}:'
    '${at.minute.toString().padLeft(2, '0')}';

/// `10 Mar 2026 09:14` in the device's own zone.
String stampLabel(DateTime at) {
  final local = at.toLocal();
  return '${InspectionDate.from(local).label} ${clockLabel(local)}';
}
