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

import 'package:fiber_scribe_backend/testing.dart';
import 'package:services_example_backend/todos/index.dart';
import 'package:services_example_backend/todos/stats.dart';
import 'package:services_example_services/gen/capabilities/database.dart';
import 'package:services_example_services/gen/services.dart';
import 'package:services_example_services/models/todo_stats.dart';
import 'package:services_example_services/src/todos/todo_service.dart';

final class _TodoList implements TodoService {
  static final Todo milk = Todo(
    id: const TodoId('0190a1b2-0000-7000-8000-000000000001'),
    title: 'Buy milk',
    done: false,
    createdAt: DateTime.utc(2026, 12, 2),
  );

  @override
  Future<Todo> add(String title) async => milk;

  @override
  Future<bool> complete(TodoId id) async => true;

  @override
  Future<List<Todo>> open() async => [milk];

  @override
  Future<TodoStats> stats() async => const TodoStats(todos: 3, done: 2);

  @override
  Future<void> type(TodoId id, {required String name}) async {}
}

void main() {
  setUp(() => Services.register<TodoService>(service: _TodoList()));
  tearDown(Services.dispose);

  group('GET /todos', () {
    test('answers the open todos of the service', () async {
      // Arrange
      final context = TestRequestContext(path: '/todos').route(null);

      // Act
      final result = await TodosGet().call(context);

      // Assert
      expect(result, isOk);
      expectJsonBody(
        result,
        body: [
          {'id': _TodoList.milk.id, 'title': 'Buy milk', 'done': false, 'created_at': '2026-12-02T00:00:00.000Z'},
        ],
      );
    });
  });

  group('GET /todos/stats', () {
    test('answers the counts of the service', () async {
      // Arrange
      final context = TestRequestContext(path: '/todos/stats').route(null);

      // Act
      final result = await StatsGet().call(context);

      // Assert
      expect(result, isOk);
      expectJsonBody(result, body: {'todos': 3, 'done': 2});
    });
  });
}
