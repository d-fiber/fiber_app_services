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
import 'package:services_example_services/gen/capabilities/cron.dart';
import 'package:services_example_services/gen/capabilities/database.dart';
import 'package:services_example_services/gen/services.dart';
import 'package:services_example_services/src/todos/purge_done.dart';

import '../support/services.dart';

void main() {
  useExampleServices();

  setUp(() => Database.unscopedSql(const System.trusted('test:purge'), 'DELETE FROM todos'));

  group('purgeDone', () {
    test('deletes the todos done and keeps the open ones', () async {
      // Arrange
      final milk = await Services.todos.todo.add('Buy milk');
      final bread = await Services.todos.todo.add('Buy bread');
      await Services.todos.todo.complete(milk.id);

      // Act
      await purgeDone(
        CronRun(system: const System.trusted('cron:purge-done'), occurrence: DateTime.utc(2026, 12, 2, 2)),
      );

      // Assert
      expect((await Services.todos.todo.pending()).map((todo) => todo.id), [bread.id]);
      expect(await Database.todos.key(milk.id).get(), isNull);
    });

    test('runs when the cron is triggered', () async {
      // Arrange
      final milk = await Services.todos.todo.add('Buy milk');
      await Services.todos.todo.complete(milk.id);

      // Act
      final isTriggered = await Cron.trigger(Cron.purgeDone);

      // Assert
      expect(isTriggered, isTrue);
      expect(await Database.todos.key(milk.id).get(), isNull);
    });
  });
}
