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
import 'package:services_example_services/gen/capabilities/cache.dart';
import 'package:services_example_services/gen/capabilities/database.dart';
import 'package:services_example_services/gen/capabilities/realtime.dart';
import 'package:services_example_services/models/todo_stats.dart';
import 'package:services_example_services/models/typing.dart';

/// The todo list: adds and completes todos, counts them, and tells who is
/// typing on one.
abstract interface class TodoService {
  /// Adds an open todo titled [title], and answers it.
  ///
  /// Throws the [Refusal] of the table for a blank title.
  Future<Todo> add(String title);

  /// Marks the todo [id] done, and answers whether it existed.
  Future<bool> complete(TodoId id);

  /// The todos still open, the oldest first.
  Future<List<Todo>> pending();

  /// How many todos there are and how many are done, read from the cache.
  Future<TodoStats> stats();

  /// Tells the clients that follow the todo [id] that [name] is typing.
  Future<void> type({required TodoId id, required String name});
}

/// The [TodoService] of the server, on the table `todos`, the cache `stats`
/// and the realtime family `typing`.
@Service()
final class TodoServiceImpl extends ServiceImpl implements TodoService {
  /// The key of the one entry of the cache `stats`.
  static const String _statsKey = 'all';

  @override
  Future<Todo> add(String title) async {
    final todo = await insert(title);
    await forgetStats();
    return todo;
  }

  @override
  Future<bool> complete(TodoId id) async {
    final updated = await markDone(id);
    await forgetStats();
    return updated > 0;
  }

  @override
  Future<List<Todo>> pending() => readPending();

  @override
  Future<TodoStats> stats() => readStats();

  @override
  Future<void> type({required TodoId id, required String name}) => publishTyping(id: id, name: name);
}

extension on TodoServiceImpl {
  Future<Todo> insert(String title) async => switch (await Database.todos.insert(TodoDraft(title: title))) {
    Written(:final value) => value,
    Rejected(:final refusal) => throw refusal,
  };

  Future<void> forgetStats() => Cache.stats.key(TodoServiceImpl._statsKey).delete();

  Future<int> markDone(TodoId id) async => switch (await Database.todos.key(id).update((todo) => todo..done(true))) {
    Written(:final value) => value,
    Rejected(:final refusal) => throw refusal,
  };

  Future<List<Todo>> readPending() =>
      Database.todos.where((todo) => todo.done.eq(false)).order((todo) => todo.createdAt).get();

  Future<TodoStats> readStats() => Cache.stats.key(TodoServiceImpl._statsKey).getOrSave(() async {
    final counts = await Database.todos.column((todo) => todo.done).among(const [true, false]).counts();
    final done = counts[true] ?? 0;
    return TodoStats(todos: done + (counts[false] ?? 0), done: done);
  });

  Future<void> publishTyping({required TodoId id, required String name}) =>
      Realtime.typing.publish(Typing(name), key: id);
}
