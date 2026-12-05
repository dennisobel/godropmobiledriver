/// Formats trip times for the driver to read.
///
/// The API sends times with an offset, e.g. `2026-10-29T06:30:00+03:00`. Dart's
/// `DateTime.parse` turns those into UTC values, so reading `.hour` straight off them showed a
/// 06:30 pickup as 03:30 in Kenya. Every helper here converts to the phone's local time first;
/// `toLocal()` on a time that is already local changes nothing.
class TimeFormat {
  TimeFormat._();

  static const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  static const _months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  static String _two(int n) => n.toString().padLeft(2, '0');

  /// "06:30"
  static String clock(DateTime time) {
    final local = time.toLocal();
    return '${_two(local.hour)}:${_two(local.minute)}';
  }

  /// The local calendar day of [time], at midnight.
  static DateTime day(DateTime time) {
    final local = time.toLocal();
    return DateTime(local.year, local.month, local.day);
  }

  /// Whole calendar days from [from] to [to] in local time (negative when [to] is earlier).
  static int calendarDaysBetween(DateTime from, DateTime to) {
    final a = day(from);
    final b = day(to);
    // Counted on UTC dates so a daylight-saving hour can't turn a day into 23 hours.
    return DateTime.utc(b.year, b.month, b.day)
        .difference(DateTime.utc(a.year, a.month, a.day))
        .inDays;
  }

  /// "Mon 8 Dec", with the year when it isn't this year.
  static String date(DateTime time, {DateTime? now}) {
    final local = time.toLocal();
    final thisYear = (now ?? DateTime.now()).toLocal().year;
    final text = '${_weekdays[local.weekday - 1]} ${local.day} ${_months[local.month - 1]}';
    return local.year == thisYear ? text : '$text ${local.year}';
  }

  /// "Today", "Tomorrow", "Yesterday", or "Mon 8 Dec".
  static String dayLabel(DateTime time, {DateTime? now}) {
    final diff = calendarDaysBetween(now ?? DateTime.now(), time);
    if (diff == 0) return 'Today';
    if (diff == 1) return 'Tomorrow';
    if (diff == -1) return 'Yesterday';
    return date(time, now: now);
  }

  /// "Today 06:30", "Tomorrow 15:30", "Mon 8 Dec, 06:30".
  static String dayAndClock(DateTime time, {DateTime? now}) {
    final label = dayLabel(time, now: now);
    final separator = label.contains(' ') ? ', ' : ' ';
    return '$label$separator${clock(time)}';
  }

  /// "5 min", "1 h", "2 h 15 min".
  static String duration(Duration d) {
    final minutes = d.inMinutes.abs();
    if (minutes < 60) return '$minutes min';
    final hours = minutes ~/ 60;
    final rest = minutes % 60;
    return rest == 0 ? '$hours h' : '$hours h $rest min';
  }

  /// How a scheduled start reads from now: "starts in 25 min", "due now", "10 min late",
  /// or null when it is more than 12 hours away (the day and time say enough then).
  static String? startsIn(DateTime start, {DateTime? now}) {
    final until = start.toLocal().difference((now ?? DateTime.now()).toLocal());
    if (until.inMinutes > 12 * 60) return null;
    if (until.inMinutes >= 1) return 'starts in ${duration(until)}';
    if (until.inMinutes > -1) return 'due now';
    return '${duration(until)} late';
  }
}
