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

import 'package:fiber_backend_services/src/cron/schedule/weekday.dart';
import 'package:fiber_backend_services/src/engine/kit.dart' show ScheduleDays;
import 'package:meta/meta.dart';

/// A day of the month a monthly schedule fires on: a fixed day, the last
/// one, the nth of a weekday, or the business day nearest a date.
///
/// The end of a month falls on the 28th to the 31st, the second Friday moves
/// from the 8th to the 14th, and a payroll due on the 15th must not run on a
/// Sunday. Each of these is a different computation; a typed value names
/// which one, where a number or a string would leave it to guess.
///
/// It is a sealed set of choices, each a constant:
///
/// | Choice | Fires on |
/// | --- | --- |
/// | [MonthDay.on] | the day given, in the months that have it |
/// | [MonthDay.last] | the last day of every month |
/// | [MonthDay.beforeLast] | a day counted back from the last |
/// | [MonthDay.nth] | the nth of a weekday, such as the second Friday |
/// | [MonthDay.lastOf] | the last of a weekday, such as the last Friday |
/// | [MonthDay.nearestBusinessDay] | the weekday nearest a date, without leaving the month |
/// | [MonthDay.lastBusinessDay] | the last weekday of the month |
///
/// A choice a month cannot satisfy, the 31st of April or the fifth Monday
/// of a month with four, skips that month.
///
/// `Schedule.monthly` takes it, written as a constant so that the compiler
/// checks its numbers.
///
/// ```dart
/// Schedule.monthly(day: MonthDay.last, at: const TimeOfDay(hour: 18));
/// Schedule.monthly(day: const MonthDay.nth(rank: 2, weekday: Weekday.friday), at: const TimeOfDay(hour: 9));
/// Schedule.monthly(day: const MonthDay.nearestBusinessDay(15), at: const TimeOfDay(hour: 8));
/// const MonthDay.on(32); // does not compile
/// ```
@immutable
sealed class MonthDay {
  /// The last day of each month, the 28th to the 31st.
  static const MonthDay last = _BeforeLast(0);

  /// The last weekday of each month: the last day, or the Friday before it
  /// when it falls on a weekend.
  static const MonthDay lastBusinessDay = _LastBusinessDay();

  /// A day of the month, built by one of the constructors below.
  const MonthDay();

  /// The [day] of each month, 1 to 31; a month without it is skipped.
  ///
  /// ```dart
  /// const MonthDay.on(1);  // the 1st of every month
  /// const MonthDay.on(31); // the 31st, in the seven months that have one
  /// ```
  const factory MonthDay.on(int day) = _OnDay;

  /// The day [days] days before the last of each month, 0 to 30; 0 is
  /// the last day itself, [MonthDay.last].
  ///
  /// ```dart
  /// const MonthDay.beforeLast(2); // the 26th in February 2026, the 29th in October
  /// ```
  const factory MonthDay.beforeLast(int days) = _BeforeLast;

  /// The [rank]th [weekday] of each month, [rank] from 1 to 5; a month with
  /// fewer is skipped.
  ///
  /// ```dart
  /// const MonthDay.nth(rank: 1, weekday: Weekday.monday); // the first Monday
  /// ```
  const factory MonthDay.nth({required int rank, required Weekday weekday}) = _NthOfWeekday;

  /// The last [weekday] of each month.
  ///
  /// ```dart
  /// const MonthDay.lastOf(Weekday.friday); // the 27th in November 2026
  /// ```
  const factory MonthDay.lastOf(Weekday weekday) = _LastOfWeekday;

  /// The weekday nearest the [day] of each month, 1 to 31, without leaving
  /// the month.
  ///
  /// A Saturday moves back to Friday and a Sunday on to Monday, unless that
  /// leaves the month: a Saturday 1st moves on to Monday 3rd, and a Sunday
  /// that ends the month back to Friday. A month without [day] is skipped.
  ///
  /// ```dart
  /// const MonthDay.nearestBusinessDay(15); // the 16th in November 2026, the 15th is a Sunday
  /// ```
  const factory MonthDay.nearestBusinessDay(int day) = _NearestBusinessDay;

  /// Throws an [ArgumentError] unless the numbers of this day are within
  /// their bounds.
  ///
  /// A constant day never fails it; a day built at run time in a production
  /// build, where the assertions of the constructors are off, can.
  @internal
  void check();

  /// This choice as the days the kit reads, which names the day of each
  /// month it fires on, or none.
  @internal
  ScheduleDays get days;
}

/// A fixed day of the month.
final class _OnDay extends MonthDay {
  /// The day, 1 to 31.
  final int day;

  /// The [day] of each month.
  const _OnDay(this.day) : assert(day >= 1 && day <= 31, 'a day goes from 1 to 31');

  @override
  void check() => _bound(value: day, low: 1, high: 31, name: 'day');

  @override
  ScheduleDays get days => ScheduleDays.dayOfMonth(day);
}

/// A day counted back from the last of the month, the last itself for 0.
final class _BeforeLast extends MonthDay {
  /// How many days before the last, 0 for the last day.
  final int count;

  /// The day [count] days before the last.
  const _BeforeLast(this.count)
    : assert(
        count >= 0 && count <= 30,
        'a month has at most 30 days before its last',
      );

  @override
  void check() => _bound(value: count, low: 0, high: 30, name: 'days');

  @override
  ScheduleDays get days => ScheduleDays.beforeLastDay(count);
}

/// The nth of a weekday in the month.
final class _NthOfWeekday extends MonthDay {
  /// Which one in the month, 1 to 5.
  final int rank;

  /// The weekday.
  final Weekday weekday;

  /// The [rank]th [weekday].
  const _NthOfWeekday({required this.rank, required this.weekday})
    : assert(rank >= 1 && rank <= 5, 'a month holds at most five of a weekday');

  @override
  void check() => _bound(value: rank, low: 1, high: 5, name: 'rank');

  @override
  ScheduleDays get days => ScheduleDays.nthWeekday(rank: rank, weekday: weekday.number);
}

/// The last of a weekday in the month.
final class _LastOfWeekday extends MonthDay {
  /// The weekday.
  final Weekday weekday;

  /// The last [weekday].
  const _LastOfWeekday(this.weekday);

  @override
  void check() {}

  @override
  ScheduleDays get days => ScheduleDays.lastWeekday(weekday.number);
}

/// The weekday nearest a day of the month, without leaving it.
final class _NearestBusinessDay extends MonthDay {
  /// The day named, 1 to 31.
  final int day;

  /// The weekday nearest [day].
  const _NearestBusinessDay(this.day) : assert(day >= 1 && day <= 31, 'a day goes from 1 to 31');

  @override
  void check() => _bound(value: day, low: 1, high: 31, name: 'day');

  @override
  ScheduleDays get days => ScheduleDays.nearestBusinessDay(day);
}

/// The last weekday of the month.
final class _LastBusinessDay extends MonthDay {
  /// The last weekday.
  const _LastBusinessDay();

  @override
  void check() {}

  @override
  ScheduleDays get days => ScheduleDays.lastBusinessDay;
}

/// Throws an [ArgumentError] naming [name] unless [value] lies between
/// [low] and [high].
void _bound({required int value, required int low, required int high, required String name}) {
  if (value < low || value > high) {
    throw ArgumentError.value(value, name, 'must be $low to $high');
  }
}
