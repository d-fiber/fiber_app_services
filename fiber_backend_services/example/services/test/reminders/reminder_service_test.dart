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
import 'package:fiber_backend_services/testing.dart';
import 'package:services_example_services/gen/capabilities/database.dart';
import 'package:services_example_services/gen/capabilities/queue.dart';
import 'package:services_example_services/gen/capabilities/sms.dart';
import 'package:services_example_services/gen/capabilities/smtp.dart';
import 'package:services_example_services/gen/services.dart';
import 'package:services_example_services/gen/testing/capabilities/queue.dart';
import 'package:services_example_services/gen/testing/capabilities/sms.dart';
import 'package:services_example_services/gen/testing/capabilities/smtp.dart';

import '../support/services.dart';

void main() {
  useExampleServices();
  late PushedJobs pushed;
  late MailOutbox mails;
  late SmsOutbox texts;

  setUp(() async {
    await Database.unscopedSql(const System.trusted('test:reminders'), 'DELETE FROM todos');
    pushed = QueueTesting.fake();
    mails = SmtpTesting.fake();
    texts = SmsTesting.fake();
  });

  tearDown(() async {
    SmsTesting.reset();
    SmtpTesting.reset();
    await QueueTesting.reset();
  });

  group('remind', () {
    test('pushes a reminder of the todo, after its delay', () async {
      // Arrange
      final todo = await Services.todos.todo.add('Call mum');

      // Act
      await Services.reminders.reminder.remind(
        todo: todo,
        email: 'ada@example.com',
        phone: '+33 6 12 34 56 78',
        delay: const Duration(hours: 1),
      );

      // Assert
      final job = pushed.of(Queue.reminders).single;
      expect(job.delay, const Duration(hours: 1));
      expect(job.data.toJson(), {
        'todo_id': todo.id,
        'title': 'Call mum',
        'email': 'ada@example.com',
        'phone': '+33612345678',
      });
    });

    test('refuses a number without its country code', () async {
      // Arrange
      final todo = await Services.todos.todo.add('Call mum');

      // Act
      Future<void> remind() =>
          Services.reminders.reminder.remind(todo: todo, email: 'ada@example.com', phone: '06 12 34');

      // Assert
      expect(remind, throwsArgumentError);
      expect(pushed.isEmpty, isTrue);
    });
  });

  group('deliverReminder', () {
    test('mails and texts a todo still open', () async {
      // Arrange
      final todo = await Services.todos.todo.add('Call mum');
      await Services.reminders.reminder.remind(todo: todo, email: 'ada@example.com', phone: '+33612345678');

      // Act
      await pushed.of(Queue.reminders).single.run();

      // Assert
      final mail = mails.sent(Smtp.reminder).single;
      expect(mail.to, MailAddress(email: 'ada@example.com'));
      expect(mail.data.title, 'Call mum');
      final text = texts.sent(Sms.reminder).single;
      expect(text.to, '+33612345678');
      expect(text.text, '"Call mum" is still to do.');
    });

    test('sends nothing for a todo done meanwhile', () async {
      // Arrange
      final todo = await Services.todos.todo.add('Call mum');
      await Services.reminders.reminder.remind(todo: todo, email: 'ada@example.com', phone: '+33612345678');
      await Services.todos.todo.complete(todo.id);

      // Act
      await pushed.of(Queue.reminders).single.run();

      // Assert
      expect(mails.isEmpty, isTrue);
      expect(texts.isEmpty, isTrue);
    });
  });
}
