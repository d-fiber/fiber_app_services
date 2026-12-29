// Copyright (C) 2026 Fiber
//
// All rights reserved. This script, including its code and logic, is the
// exclusive property of Fiber. Redistribution, reproduction,
// or modification of any part of this script is strictly prohibited
// without prior written permission from Fiber.
//
// Conditions of use:
// - The code may not be copied, duplicated, or used, in whole or in part,
//   for any purpose without explicit authorization.
// - Redistribution of this code, with or without modification, is not
//   permitted unless expressly agreed upon by Fiber.
// - The name "Fiber" and any associated branding, logos, or
//   trademarks may not be used to endorse or promote derived products
//   or services without prior written approval.
//
// Disclaimer:
// THIS SCRIPT AND ITS CODE ARE PROVIDED "AS IS" WITHOUT WARRANTY OF ANY KIND,
// EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE, OR NON-INFRINGEMENT. IN NO EVENT SHALL
// Fiber BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL,
// EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING BUT NOT LIMITED TO LOSS OF USE,
// DATA, PROFITS, OR BUSINESS INTERRUPTION) ARISING OUT OF OR RELATED TO THE USE
// OR INABILITY TO USE THIS SCRIPT, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
//
// Unauthorized copying or reproduction of this script, in whole or in part,
// is a violation of applicable intellectual property laws and will result
// in legal action.

import 'package:fiber_backend_services/src/engine/kit.dart';
import 'package:test/test.dart';

void main() {
  List<DateTime> series({required CronSchedule schedule, required DateTime after, required int count}) {
    final instants = <DateTime>[];
    var at = after;
    for (var index = 0; index < count; index++) {
      at = schedule.next(at)!;
      instants.add(at);
    }
    return instants;
  }

  test('gives the instants scribe computed in Dart across summer time', () {
    final paris = CronSchedule.calendar(
      zone: 'Europe/Paris',
      days: ScheduleDays.everyDay,
      times: const [CalendarTime(hour: 2, minute: 30)],
    );
    expect(series(schedule: paris, after: DateTime.utc(2026, 3, 27), count: 5), [
      DateTime.utc(2026, 3, 27, 1, 30),
      DateTime.utc(2026, 3, 28, 1, 30),
      DateTime.utc(2026, 3, 30, 0, 30),
      DateTime.utc(2026, 3, 31, 0, 30),
      DateTime.utc(2026, 4, 1, 0, 30),
    ]);
    expect(series(schedule: paris, after: DateTime.utc(2026, 10, 23), count: 5), [
      DateTime.utc(2026, 10, 23, 0, 30),
      DateTime.utc(2026, 10, 24, 0, 30),
      DateTime.utc(2026, 10, 25, 1, 30),
      DateTime.utc(2026, 10, 26, 1, 30),
      DateTime.utc(2026, 10, 27, 1, 30),
    ]);
    final newYork = CronSchedule.calendar(
      zone: 'America/New_York',
      days: ScheduleDays.everyDay,
      times: const [CalendarTime(hour: 1, minute: 30)],
    );
    expect(series(schedule: newYork, after: DateTime.utc(2026, 10, 30), count: 5), [
      DateTime.utc(2026, 10, 30, 5, 30),
      DateTime.utc(2026, 10, 31, 5, 30),
      DateTime.utc(2026, 11, 1, 5, 30),
      DateTime.utc(2026, 11, 2, 6, 30),
      DateTime.utc(2026, 11, 3, 6, 30),
    ]);
  });

  test('gives the days of the month scribe computed in Dart', () {
    final lastSunday = CronSchedule.calendar(
      zone: 'Europe/Paris',
      days: const ScheduleDays.lastWeekday(0),
      times: const [CalendarTime(hour: 2, minute: 30)],
    );
    expect(series(schedule: lastSunday, after: DateTime.utc(2026, 2), count: 3), [
      DateTime.utc(2026, 2, 22, 1, 30),
      DateTime.utc(2026, 4, 26, 0, 30),
      DateTime.utc(2026, 5, 31, 0, 30),
    ]);
    final nearest = CronSchedule.calendar(
      zone: 'UTC',
      days: const ScheduleDays.nearestBusinessDay(1),
      times: const [CalendarTime(hour: 8, minute: 0)],
    );
    expect(series(schedule: nearest, after: DateTime.utc(2026, 7, 2), count: 2), [
      DateTime.utc(2026, 8, 3, 8),
      DateTime.utc(2026, 9, 1, 8),
    ]);
    final workdays = CronSchedule.calendar(
      zone: 'America/New_York',
      days: ScheduleDays.weekdays(const [1, 2, 3, 4, 5]),
      times: const [CalendarTime(hour: 9, minute: 0)],
    );
    expect(series(schedule: workdays, after: DateTime.utc(2026, 10, 30), count: 2), [
      DateTime.utc(2026, 10, 30, 13),
      DateTime.utc(2026, 11, 2, 14),
    ]);
    expect(
      CronSchedule.calendar(
        zone: 'UTC',
        days: ScheduleDays.lastBusinessDay,
        times: const [CalendarTime(hour: 16, minute: 0)],
      ).next(DateTime.utc(2026, 5)),
      DateTime.utc(2026, 5, 29, 16),
    );
  });

  test('walks a period on the grid, to the microsecond', () {
    final halfHours = CronSchedule.every(const Duration(minutes: 30));
    expect(
      halfHours.next(DateTime.utc(2026, 10, 1, 9, 1)),
      DateTime.utc(2026, 10, 1, 9, 30),
    );
    final daily = CronSchedule.calendar(
      zone: 'UTC',
      days: ScheduleDays.everyDay,
      times: const [CalendarTime(hour: 6, minute: 0)],
    );
    expect(
      daily.next(DateTime.utc(2026, 10, 1, 5, 59, 59, 999, 999)),
      DateTime.utc(2026, 10, 1, 6),
    );
    expect(
      daily.next(DateTime.utc(2026, 10, 1, 6)),
      DateTime.utc(2026, 10, 2, 6),
    );
  });

  test('draws the starts scribe drew in Dart', () {
    final occurrence = DateTime.utc(2026, 10, 1, 10);
    final following = DateTime.utc(2026, 10, 1, 11);
    DateTime start(String name) => jitteredStart(
      name: name,
      max: const Duration(minutes: 10),
      occurrence: occurrence,
      following: following,
    );
    expect(start('report'), DateTime.utc(2026, 10, 1, 10, 9, 16, 952));
    expect(start('nuit 🌙').microsecondsSinceEpoch, 1790849262775000);
    expect(
      () => jitteredStart(
        name: 'report',
        max: const Duration(minutes: 10),
        occurrence: occurrence,
        following: occurrence,
      ),
      throwsA(
        isA<KitFailure>().having((f) => f.kind, 'kind', KitFailureKind.invalid),
      ),
    );
  });

  test('names the release and the zones of its database', () {
    final zones = timeZones();
    expect(zones.release, '2026f');
    expect(zones.names, containsAll(['UTC', 'Europe/Paris', 'Etc/GMT+5']));
  });

  test('refuses an unknown zone, a time out of bounds and a broken period', () {
    final invalid = throwsA(
      isA<KitFailure>().having((f) => f.kind, 'kind', KitFailureKind.invalid),
    );
    expect(
      () => CronSchedule.calendar(
        zone: 'Europe/paris',
        days: ScheduleDays.everyDay,
        times: const [CalendarTime(hour: 8, minute: 0)],
      ),
      invalid,
    );
    expect(
      () => CronSchedule.calendar(
        zone: 'UTC',
        days: const ScheduleDays.dayOfMonth(32),
        times: const [CalendarTime(hour: 8, minute: 0)],
      ),
      invalid,
    );
    expect(
      () => CronSchedule.calendar(
        zone: 'UTC',
        days: ScheduleDays.everyDay,
        times: const [CalendarTime(hour: 24, minute: 0)],
      ),
      invalid,
    );
    expect(
      () => CronSchedule.every(const Duration(seconds: 90)),
      invalid,
    );
  });
}
