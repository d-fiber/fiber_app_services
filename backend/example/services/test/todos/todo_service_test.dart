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

import 'dart:convert';

import 'package:fiber_backend_services/fiber_backend_services.dart';
import 'package:fiber_backend_services/testing.dart';
import 'package:services_example_services/gen/capabilities/cache.dart';
import 'package:services_example_services/gen/capabilities/database.dart';
import 'package:services_example_services/gen/capabilities/realtime.dart';
import 'package:services_example_services/gen/services.dart';
import 'package:services_example_services/models/todo_stats.dart';

import '../support/services.dart';

void main() {
  useExampleServices();

  setUp(() async {
    await Database.unscopedSql(const System.trusted('test:todos'), 'DELETE FROM todos');
    await Cache.stats.all.delete();
  });

  group('add', () {
    test('keeps an open todo', () async {
      // Act
      final todo = await Services.todos.todo.add('Buy milk');

      // Assert
      expect(todo.title, 'Buy milk');
      expect(todo.done, isFalse);
      expect(await Database.todos.key(todo.id).get(), isNotNull);
    });

    test('refuses a blank title', () async {
      // Act
      final adding = Services.todos.todo.add('   ');

      // Assert
      await expectLater(adding, throwsA(isA<Refusal>()));
    });

    test('sends the new row to the clients of the table', () async {
      // Arrange
      final events = await Database.todos.events();
      final created = events.map((event) => jsonDecode(event.data) as Map<String, Object?>).first;

      // Act
      final todo = await Services.todos.todo.add('Buy milk');

      // Assert
      final change = await created.timeout(const Duration(seconds: 10));
      expect(change['kind'], 'created');
      expect((change['row']! as Map<String, Object?>)['id'], todo.id);
    });
  });

  group('complete', () {
    test('marks the todo done and takes it out of the open ones', () async {
      // Arrange
      final milk = await Services.todos.todo.add('Buy milk');
      final bread = await Services.todos.todo.add('Buy bread');

      // Act
      final isCompleted = await Services.todos.todo.complete(milk.id);

      // Assert
      expect(isCompleted, isTrue);
      expect((await Services.todos.todo.pending()).map((todo) => todo.id), [bread.id]);
    });

    test('answers false for a todo that does not exist', () async {
      // Act
      final isCompleted = await Services.todos.todo.complete(const TodoId('0190a1b2-0000-7000-8000-000000000000'));

      // Assert
      expect(isCompleted, isFalse);
    });
  });

  group('open', () {
    test('lists the open todos, the oldest first', () async {
      // Arrange
      final first = await Services.todos.todo.add('First');
      final second = await Services.todos.todo.add('Second');

      // Act
      final open = await Services.todos.todo.pending();

      // Assert
      expect(open.map((todo) => todo.id), [first.id, second.id]);
    });
  });

  group('stats', () {
    test('counts the todos and those done', () async {
      // Arrange
      final milk = await Services.todos.todo.add('Buy milk');
      await Services.todos.todo.add('Buy bread');
      await Services.todos.todo.complete(milk.id);

      // Act
      final stats = await Services.todos.todo.stats();

      // Assert
      expect(stats.toJson(), const TodoStats(todos: 2, done: 1).toJson());
    });

    test('answers the counts kept in the cache', () async {
      // Arrange
      await Cache.stats.key('all').save(const TodoStats(todos: 9, done: 4));

      // Act
      final stats = await Services.todos.todo.stats();

      // Assert
      expect(stats.toJson(), const TodoStats(todos: 9, done: 4).toJson());
    });

    test('counts again once a todo is added', () async {
      // Arrange
      await Services.todos.todo.stats();

      // Act
      await Services.todos.todo.add('Buy milk');

      // Assert
      expect((await Services.todos.todo.stats()).todos, 1);
    });
  });

  group('type', () {
    test('tells the clients of the todo who is typing', () async {
      // Arrange
      final todo = await Services.todos.todo.add('Buy milk');
      final typing = Realtime.typing.events(todo.id).first;

      // Act
      await Services.todos.todo.type(id: todo.id, name: 'Ada');

      // Assert
      final event = await typing.timeout(const Duration(seconds: 10));
      expect(jsonDecode(event.data), {'name': 'Ada'});
    });
  });
}
