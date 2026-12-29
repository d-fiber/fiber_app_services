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

import 'package:fiber_backend_services/src/engine/kit/call/call.dart';
import 'package:fiber_backend_services/src/engine/kit/call/codec.dart';

/// The operations of `engine_kit::op` this file calls.
abstract final class _Op {
  /// `SCHEDULE_EVERY`.
  static const int every = 0x0801;

  /// `SCHEDULE_CALENDAR`.
  static const int calendar = 0x0802;

  /// `SCHEDULE_NEXT`.
  static const int next = 0x0803;

  /// `SCHEDULE_JITTER`.
  static const int jitter = 0x0804;

  /// `SCHEDULE_ZONES`.
  static const int zones = 0x0805;
}

/// The days a [CronSchedule.calendar] fires on: every day, some weekdays,
/// or one day of each month named by its rule.
///
/// Weekdays are numbered as cron numbers them, 0 for Sunday to 6 for
/// Saturday. A rule that names no day in a month, the 31st of April or a
/// fifth Monday that does not come, skips that month. The kit checks the
/// numbers when the schedule is built.
///
/// ```dart
/// ScheduleDays.weekdays(const [1, 2, 3, 4, 5]); // Monday to Friday
/// const ScheduleDays.nthWeekday(rank: 2, weekday: 5);          // the second Friday
/// ScheduleDays.lastBusinessDay;
/// ```
final class ScheduleDays {
  /// Every day.
  static const ScheduleDays everyDay = ScheduleDays._(kind: 0);

  /// The last weekday of each month: the last day, or the Friday before it
  /// when it falls on a weekend.
  static const ScheduleDays lastBusinessDay = ScheduleDays._(kind: 7);

  /// The kind of days, 0 to 7, as `SCHEDULE_CALENDAR` numbers them.
  final int _kind;

  /// The first number of this kind: the set of weekdays, the day, the
  /// count of days or the rank; 0 when it has none.
  final int _first;

  /// The weekday of the nth weekday, 0 for the other kinds.
  final int _second;

  /// The days of [_kind], numbered as `SCHEDULE_CALENDAR` reads them, with
  /// its numbers [_first] and [_second].
  const ScheduleDays._({required this._kind, this._first = 0, this._second = 0});

  /// The days that fall on one of [weekdays], 0 for Sunday to 6 for
  /// Saturday; a weekday given twice counts once.
  factory ScheduleDays.weekdays(Iterable<int> weekdays) => ScheduleDays._(
    kind: 1,
    first: weekdays.fold(0, (set, weekday) => set | 1 << weekday),
  );

  /// The [day] of each month, 1 to 31.
  const ScheduleDays.dayOfMonth(int day) : this._(kind: 2, first: day);

  /// The day [days] days before the last of each month, 0 to 30; 0 is the
  /// last day.
  const ScheduleDays.beforeLastDay(int days) : this._(kind: 3, first: days);

  /// The [rank]th [weekday] of each month, [rank] 1 to 5.
  const ScheduleDays.nthWeekday({required int rank, required int weekday})
    : this._(kind: 4, first: rank, second: weekday);

  /// The last [weekday] of each month.
  const ScheduleDays.lastWeekday(int weekday) : this._(kind: 5, first: weekday);

  /// The weekday nearest the [day] of each month, 1 to 31, without leaving
  /// the month: a Saturday moves back to Friday and a Sunday on to Monday,
  /// unless that leaves the month.
  const ScheduleDays.nearestBusinessDay(int day) : this._(kind: 6, first: day);

  /// Writes these days as `SCHEDULE_CALENDAR` reads them.
  void _write(KitWriter arguments) {
    arguments.u8(_kind);
    switch (_kind) {
      case 1 || 2 || 3 || 5 || 6:
        arguments.u8(_first);
      case 4:
        arguments
          ..u8(_first)
          ..u8(_second);
    }
  }
}

/// A schedule of a cron, computed by the kit: the instants its occurrences
/// fire on, the same on every instance of a fleet whatever its language.
///
/// The instances of a fleet never talk to agree on an instant: each one
/// asks its schedule for the next occurrence, then takes the lock of that
/// instant. Two instances computing two different instants would each run
/// the occurrence; reaching the same
/// computation, they cannot. The rules of the zones come from the IANA
/// database the kit embeds, summer time included ([timeZones] names its
/// release).
///
/// A schedule is built once, from a period or from times of day, and asked
/// for its next occurrence after each one.
///
/// ```dart
/// final digest = CronSchedule.calendar(
///   zone: 'Europe/Paris',
///   days: ScheduleDays.everyDay,
///   times: const [(8, 0)],
/// );
/// digest.next(DateTime.utc(2026, 7)); // 2026-07-01 06:00 UTC
/// ```
final class CronSchedule {
  /// The handle of the schedule in the kit.
  final int _handle;

  /// Every [period], on the grid that starts at the Unix epoch.
  ///
  /// Throws a [KitFailure] of kind invalid unless [period] is a whole
  /// number of minutes, at least one.
  ///
  /// ```dart
  /// CronSchedule.every(const Duration(minutes: 30)); // :00 and :30, UTC
  /// ```
  factory CronSchedule.every(Duration period) => CronSchedule._(
    kitCall(
      op: _Op.every,
      write: (arguments) => arguments.i64(period.inMilliseconds),
    ).u64(),
  );

  /// At each of [times], `(hour, minute)` pairs, on [days], on the clocks of
  /// the IANA zone [zone], such as `Europe/Paris` or `UTC`.
  ///
  /// A clock reading the change to summer time skips does not happen that
  /// day; a reading the change back repeats happens once.
  ///
  /// Throws a [KitFailure] of kind invalid for an unknown zone, no time, a
  /// time outside 00:00 to 23:59, or days out of their bounds.
  ///
  /// ```dart
  /// CronSchedule.calendar(
  ///   zone: 'America/New_York',
  ///   days: ScheduleDays.weekdays(const [1, 2, 3, 4, 5]),
  ///   times: const [CalendarTime(hour: 9, minute: 0)],
  /// );
  /// ```
  factory CronSchedule.calendar({
    required String zone,
    required ScheduleDays days,
    required List<CalendarTime> times,
  }) => CronSchedule._(
    kitCall(
      op: _Op.calendar,
      write: (arguments) {
        arguments.text(zone);
        days._write(arguments);
        arguments.u32(times.length);
        for (final time in times) {
          arguments
            ..u8(time.hour)
            ..u8(time.minute);
        }
      },
    ).u64(),
  );

  /// The schedule of [_handle].
  CronSchedule._(this._handle) {
    kitHandles.attach(this, _handle);
  }

  /// The handle of the schedule in the engine, which `CronDeclared.schedule`
  /// gives the scheduler of the crons.
  int get handle => _handle;

  /// The first instant strictly after [after], in UTC, or null when there
  /// is none in the next thirty years.
  ///
  /// [after] is read to the microsecond, so `next(next(t))` moves forward.
  ///
  /// ```dart
  /// CronSchedule.every(const Duration(minutes: 30))
  ///     .next(DateTime.utc(2026, 10, 1, 9, 1)); // 09:30 UTC
  /// ```
  DateTime? next(DateTime after) {
    final reader = kitCall(
      op: _Op.next,
      write: (arguments) => arguments
        ..u64(_handle)
        ..i64(after.microsecondsSinceEpoch),
    );
    if (!reader.boolean()) return null;
    return DateTime.fromMicrosecondsSinceEpoch(reader.i64(), isUtc: true);
  }
}

/// The instant the [occurrence] of the cron [name] starts at, spread by a
/// delay below [max] and below the time to its [following] occurrence.
///
/// The delay is drawn from [name] and [occurrence], so every instance of a
/// fleet, in any language, starts the occurrence at the same instant, and
/// two crons scheduled together start apart. It is a whole number of
/// milliseconds.
///
/// Throws a [KitFailure] of kind invalid when no delay of a millisecond
/// fits, [following] not after [occurrence] or [max] too short.
///
/// ```dart
/// jitteredStart(
///   name: 'report',
///   max: const Duration(minutes: 10),
///   occurrence: DateTime.utc(2026, 10, 1, 10),
///   following: DateTime.utc(2026, 10, 1, 11),
/// ); // 2026-10-01 10:09:16.952 UTC
/// ```
DateTime jitteredStart({
  required String name,
  required Duration max,
  required DateTime occurrence,
  required DateTime following,
}) => DateTime.fromMicrosecondsSinceEpoch(
  kitCall(
    op: _Op.jitter,
    write: (arguments) => arguments
      ..text(name)
      ..i64(max.inMicroseconds)
      ..i64(occurrence.microsecondsSinceEpoch)
      ..i64(following.microsecondsSinceEpoch),
  ).i64(),
  isUtc: true,
);

/// The time zones the kit knows: the `release` of the IANA database it
/// embeds, such as `2026f`, and every name that database holds, links
/// included.
///
/// ```dart
/// timeZones().names.contains('Europe/Paris'); // true
/// ```
TimeZones timeZones() {
  final reader = kitCall(op: _Op.zones, write: (_) {});
  return TimeZones(release: reader.text(), names: reader.texts());
}

/// The time zones the kit knows, as [timeZones] lists them.
///
/// ```dart
/// final zones = timeZones();
/// zones.release; // 2026f
/// ```
final class TimeZones {
  /// The release of the IANA database, such as `2026f`.
  final String release;

  /// Every name of the database, links included.
  final List<String> names;

  /// The zones of the IANA database [release], by their [names].
  const TimeZones({required this.release, required this.names});
}

/// A time of the day on the clock of a zone, from 00:00 to 23:59, at
/// which a calendar schedule runs.
///
/// ```dart
/// const nine = CalendarTime(hour: 9, minute: 0);
/// ```
final class CalendarTime {
  /// The hour, 0 to 23.
  final int hour;

  /// The minute, 0 to 59.
  final int minute;

  /// The time at [hour] and [minute].
  const CalendarTime({required this.hour, required this.minute});
}
