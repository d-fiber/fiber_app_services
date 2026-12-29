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

/// A reminder of an open todo, which the queue `reminders` carries to
/// `deliverReminder` and the SMS `reminder` writes its text from.
final class Reminder extends JsonModel {
  /// The todo to remind of.
  final TodoId todoId;

  /// The title of the todo when the reminder was set.
  final String title;

  /// The address the reminder is mailed to.
  final String email;

  /// The number the reminder is texted to, in international form.
  final String phone;

  /// A reminder of the todo [todoId], titled [title], for [email] and [phone].
  const Reminder({required this.todoId, required this.title, required this.email, required this.phone});

  /// The reminder [json] holds, as [toJson] wrote it.
  ///
  /// Throws a [FormatException] when a field is missing or not a string.
  factory Reminder.fromJson(Map<String, Object?> json) => switch (json) {
    {
      'todo_id': final String todoId,
      'title': final String title,
      'email': final String email,
      'phone': final String phone,
    } =>
      Reminder(todoId: TodoId(todoId), title: title, email: email, phone: phone),
    _ => throw const FormatException('Expected a todo_id, a title, an email and a phone.'),
  };

  @override
  Map<String, Object?> toJson() => {'todo_id': todoId, 'title': title, 'email': email, 'phone': phone};
}
