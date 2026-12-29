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
import 'package:fiber_backend_services/registry.dart' show ProjectCapabilities;
import 'package:services_example_services/gen/capabilities/auth.dart' as scribe_auth;
import 'package:services_example_services/gen/capabilities/cron.dart' as scribe_cron;
import 'package:services_example_services/gen/capabilities/database.dart' as scribe_model_3;
import 'package:services_example_services/gen/capabilities/queue.dart' as scribe_queue;
import 'package:services_example_services/models/reminder.dart' as scribe_model_0;
import 'package:services_example_services/models/todo_stats.dart' as scribe_model_1;
import 'package:services_example_services/models/typing.dart' as scribe_model_2;

/// What this package declares of its capabilities, which `Services.initialize()` initializes them with: its
/// queues, its crons, its roles, its models, and the migrations of the folder [migrations], if any.
ProjectCapabilities projectCapabilities({String? migrations}) => ProjectCapabilities(
  queues: [scribe_queue.Queue.reminders],
  crons: [scribe_cron.Cron.purgeDone],
  roles: [scribe_auth.Auth.user],
  realtimes: projectRealtimes,
  registerModels: registerProjectModels,
  registerMigrations: () =>
      Migrations.register('app', migrations == null ? const [] : Migrations.read(migrations), tables: projectTables),
);

/// Registers the `fromJson` of every model of this package, so that a body or a job decodes into it.
void registerProjectModels() {
  Models.register<scribe_model_0.Reminder>(scribe_model_0.Reminder.fromJson);
  Models.register<scribe_model_1.TodoStats>(scribe_model_1.TodoStats.fromJson);
  Models.register<scribe_model_2.Typing>(scribe_model_2.Typing.fromJson);
  Models.register<scribe_model_3.Todo>(scribe_model_3.Todo.fromJson);
}

/// The tables of this package, which the migrations of `app` are checked against.
final List<TableSchema> projectTables = [scribe_model_3.todoTable.schema];

/// The realtimes of the tables of this package, which `Services.initialize()` starts with the database.
final List<TableRealtime<JsonModel, Where<Object?>>> projectRealtimes = [scribe_model_3.todoRealtime];
