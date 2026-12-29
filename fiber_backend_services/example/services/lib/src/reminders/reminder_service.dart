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

import 'package:fiber_backend_services/fiber_backend_services.dart';
import 'package:services_example_services/gen/capabilities/database.dart';
import 'package:services_example_services/gen/capabilities/queue.dart';
import 'package:services_example_services/models/reminder.dart';

/// The reminders of open todos, which the queue `reminders` delivers by
/// mail and by SMS.
abstract interface class ReminderService {
  /// Reminds [email] and [phone] of [todo] once [delay] passed, and answers
  /// the job that will.
  ///
  /// Throws an [ArgumentError] for a [phone] that is not a number in
  /// international form.
  Future<JobId<Reminder>> remind({required Todo todo, required String email, required String phone, Duration? delay});
}

/// The [ReminderService] of the server, on the queue `reminders`.
@Service()
final class ReminderServiceImpl extends ServiceImpl implements ReminderService {
  @override
  Future<JobId<Reminder>> remind({required Todo todo, required String email, required String phone, Duration? delay}) {
    final number = internationalNumber(phone);
    return push(todo: todo, email: email, phone: number, delay: delay);
  }
}

extension on ReminderServiceImpl {
  String internationalNumber(String phone) =>
      normalizePhone(phone) ?? (throw ArgumentError.value(phone, 'phone', 'is not an international number'));

  Future<JobId<Reminder>> push({required Todo todo, required String email, required String phone, Duration? delay}) =>
      Queue.reminders.push(
        Reminder(todoId: todo.id, title: todo.title, email: email, phone: phone),
        delay: delay,
      );
}
