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

import 'package:fiber_backend_services/capabilities.dart';
import 'package:fiber_observable/fiber_observable.dart';
import 'package:test/test.dart';

import '../../queue/support/jobs.dart';

void main() {
  final ran = <List<Object>>[];
  late QueueClient<Note> emails;
  late QueueClient<Note> reminders;

  setUp(() {
    ran.clear();
    emails = textQueue(name: 'emails', handle: (message) async => ran.add([message.data.text, message.attempt]));
    reminders = textQueue(name: 'reminders', handle: (_) async {});
  });
  tearDown(QueueCapability.reset);

  test(
    'keeps the jobs pushed to each queue, typed, without opening it',
    () async {
      final pushed = QueueCapability.fake();
      final id = await emails.push(const Note('welcome'));
      await reminders.push(
        const Note('tomorrow'),
        delay: const Duration(days: 1),
      );
      final email = pushed.of(emails).single;
      expect(email.id, id);
      expect(email.data.text, 'welcome');
      expect(email.delay, null);
      expect(pushed.of(reminders).single.delay, const Duration(days: 1));
    },
  );

  test(
    'keeps the jobs of all.push in their order, with their identifiers',
    () async {
      final pushed = QueueCapability.fake();
      expect(pushed.isEmpty, isTrue);
      final ids = await emails.all.push([const Note('a'), const Note('b')]);
      expect(pushed.of(emails).map((job) => job.id).toList(), ids);
      expect(pushed.of(emails).map((job) => job.data.text).toList(), ['a', 'b']);
      expect(pushed.of(reminders), isEmpty);
    },
  );

  test(
    'runs the handler of the queue on a kept job, at its first attempt',
    () async {
      final pushed = QueueCapability.fake();
      await emails.push(const Note('welcome'));
      await pushed.of(emails).single.run();
      expect(ran, [
        ['welcome', 1],
      ]);
    },
  );

  test('removes a kept job its queue cancels', () async {
    final pushed = QueueCapability.fake();
    final id = await reminders.push(const Note('tomorrow'));
    expect(await reminders.cancel(id), isTrue);
    expect(await reminders.cancel(id), isFalse);
    expect(pushed.of(reminders), isEmpty);
  });

  test('stops keeping jobs once reset', () async {
    QueueCapability.fake();
    await QueueCapability.reset();
    expect(
      () => emails.push(const Note('sent for real')),
      throwsA(isA<NotInitializedError>()),
    );
  });
}
