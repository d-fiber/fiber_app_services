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

// GENERATED CODE - DO NOT MODIFY BY HAND

import 'package:fiber_backend_services/fiber_backend_services.dart';
import 'package:services_example_services/gen/capabilities/database.dart' as gen_capabilities_database_lib;
import 'package:services_example_services/models/reminder.dart' as models_reminder_lib;
import 'package:services_example_services/models/todo_stats.dart' as models_todo_stats_lib;
import 'package:services_example_services/models/typing.dart' as models_typing_lib;

/// The models and the migrations of this project, registered in a test as the generated server registers them before it
/// migrates.
abstract final class DatabaseTesting {
  /// Registers every model of `lib/` in `Models`, so that a route reads one as its body and a queue as its job.
  static void registerModels() {
    Models.register<models_reminder_lib.Reminder>(models_reminder_lib.Reminder.fromJson);
    Models.register<models_todo_stats_lib.TodoStats>(models_todo_stats_lib.TodoStats.fromJson);
    Models.register<models_typing_lib.Typing>(models_typing_lib.Typing.fromJson);
    Models.register<gen_capabilities_database_lib.Todo>(gen_capabilities_database_lib.Todo.fromJson);
  }

  /// The tables of the models of `lib/`, which the migrations build.
  static List<TableSchema> get tables => [gen_capabilities_database_lib.todoTable.schema];

  /// The realtimes of the tables of `lib/`, which `TableRealtime.initialize` starts.
  static List<TableRealtime<JsonModel, Where<Object?>>> get realtimes => [gen_capabilities_database_lib.todoRealtime];

  /// Registers [migrations] as the migrations of the project, under `app`, with [tables], which
  /// `DatabaseCapability.migrate` then compares with the database.
  static void registerMigrations(List<Migration> migrations) => Migrations.register('app', migrations, tables: tables);
}
