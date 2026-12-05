import 'package:flutter_test/flutter_test.dart';
import 'package:go_drop/core/utils/time_format.dart';

/// Trip times come from the API with an offset and parse as UTC; every label the driver
/// reads must be in the phone's local time.
void main() {
  final now = DateTime(2026, 12, 4, 10, 0); // a Friday

  String two(int n) => n.toString().padLeft(2, '0');

  test('clock shows the local wall time of an API timestamp', () {
    final fromApi = DateTime.parse('2026-10-29T06:30:00+03:00');
    expect(fromApi.isUtc, isTrue);
    final local = fromApi.toLocal();
    expect(TimeFormat.clock(fromApi), '${two(local.hour)}:${two(local.minute)}');
    expect(TimeFormat.clock(DateTime(2026, 12, 4, 6, 5)), '06:05');
  });

  test(
    'in Kenya a 06:30 pickup reads 06:30, not 03:30',
    () {
      expect(TimeFormat.clock(DateTime.parse('2026-10-29T06:30:00+03:00')), '06:30');
    },
    skip: DateTime(2026, 10, 29).timeZoneOffset == const Duration(hours: 3)
        ? false
        : 'only meaningful where the phone is on UTC+3',
  );

  test('calendar days count local midnights, not 24-hour blocks', () {
    expect(TimeFormat.calendarDaysBetween(now, DateTime(2026, 12, 4, 23, 59)), 0);
    expect(TimeFormat.calendarDaysBetween(now, DateTime(2026, 12, 5, 0, 1)), 1);
    expect(TimeFormat.calendarDaysBetween(now, DateTime(2026, 12, 3, 23, 0)), -1);
  });

  test('date adds the year only when it is not this year', () {
    expect(TimeFormat.date(DateTime(2026, 12, 8), now: now), 'Tue 8 Dec');
    expect(TimeFormat.date(DateTime(2027, 1, 4), now: now), 'Mon 4 Jan 2027');
  });

  test('dayLabel says Today, Tomorrow and Yesterday, then the date', () {
    expect(TimeFormat.dayLabel(DateTime(2026, 12, 4, 23, 59), now: now), 'Today');
    expect(TimeFormat.dayLabel(DateTime(2026, 12, 5, 0, 1), now: now), 'Tomorrow');
    expect(TimeFormat.dayLabel(DateTime(2026, 12, 3, 6), now: now), 'Yesterday');
    expect(TimeFormat.dayLabel(DateTime(2026, 12, 8, 6), now: now), 'Tue 8 Dec');
  });

  test('dayAndClock', () {
    expect(TimeFormat.dayAndClock(DateTime(2026, 12, 4, 6, 30), now: now), 'Today 06:30');
    expect(TimeFormat.dayAndClock(DateTime(2026, 12, 5, 6, 30), now: now), 'Tomorrow 06:30');
    expect(TimeFormat.dayAndClock(DateTime(2026, 12, 8, 15, 5), now: now), 'Tue 8 Dec, 15:05');
  });

  test('duration', () {
    expect(TimeFormat.duration(const Duration(minutes: 5)), '5 min');
    expect(TimeFormat.duration(const Duration(minutes: 60)), '1 h');
    expect(TimeFormat.duration(const Duration(minutes: 135)), '2 h 15 min');
    expect(TimeFormat.duration(const Duration(minutes: -10)), '10 min');
  });

  test('startsIn counts down, then says due, then how late', () {
    expect(TimeFormat.startsIn(now.add(const Duration(minutes: 25)), now: now), 'starts in 25 min');
    expect(
      TimeFormat.startsIn(now.add(const Duration(hours: 2, minutes: 15)), now: now),
      'starts in 2 h 15 min',
    );
    expect(TimeFormat.startsIn(now.add(const Duration(seconds: 30)), now: now), 'due now');
    expect(TimeFormat.startsIn(now.subtract(const Duration(seconds: 30)), now: now), 'due now');
    expect(TimeFormat.startsIn(now.subtract(const Duration(minutes: 10)), now: now), '10 min late');
    expect(TimeFormat.startsIn(now.add(const Duration(hours: 13)), now: now), isNull);
  });
}
