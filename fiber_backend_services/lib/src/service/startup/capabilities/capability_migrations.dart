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

import 'package:fiber_backend_services/src/auth/auth_capability.dart';
import 'package:fiber_backend_services/src/bucket/bucket_capability.dart';
import 'package:fiber_backend_services/src/cron/cron_capability.dart';
import 'package:fiber_backend_services/src/engine/kit.dart' show SetupTables, capabilityTables;
import 'package:fiber_backend_services/src/queue/queue_capability.dart';
import 'package:fiber_backend_services/src/smtp/smtp_capability.dart';
import 'package:meta/meta.dart';

/// The tables and the migrations a scribe server registers: the tables of
/// each capability it initializes, and the migrations of the project.
///
/// The engine decides the order (`capabilityTables`). The server registers
/// them as it initializes each capability, and the database program of
/// `scribe_cli`, which shows and applies the migrations
/// of a project without initializing anything, registers the same ones: both go
/// through [register], so the program never creates a table the server
/// would not, and never misses one. The tables of scribe are no migration:
/// `DatabaseCapability.migrate` creates them first, at each start, so a
/// migration of the project, under `app`, may reference `__accounts__`.
///
/// Each flag says whether the server initializes that capability; [app]
/// registers the migrations of the project, when it has any.
///
/// ```dart
/// CapabilityMigrations(
///   auth: true,
///   app: () => Migrations.register('app', Migrations.read('migrations')),
///   cron: true,
/// ).register();
/// await DatabaseCapability.migrate();
/// ```
final class CapabilityMigrations {
  /// Whether the server initializes the mail, whose suppression list lives in
  /// Postgres.
  final bool isMail;

  /// Whether the server initializes the storage, whose index lives in Postgres.
  final bool isBucket;

  /// Whether the server initializes `auth`, for a project that declares a role.
  final bool isAuth;

  /// Registers the migrations of the project under `app`, or null for a
  /// project without any.
  final void Function()? app;

  /// Whether the server initializes queues, its own for the mail and the SMS
  /// included, whose outbox lives in Postgres.
  final bool isQueue;

  /// Whether the server initializes crons, the sweep of `auth` and the
  /// reconciliation of the storage included, whose pauses and last runs
  /// live in Postgres.
  final bool isCron;

  /// The tables of a server that initializes what the flags say, with the
  /// migrations of the project registered by [app].
  const CapabilityMigrations({
    this.isMail = false,
    this.isBucket = false,
    this.isAuth = false,
    this.app,
    this.isQueue = false,
    this.isCron = false,
  });

  /// Registers the tables of every capability this server initializes, then the
  /// migrations of the project.
  ///
  /// A capability that registered its tables when it was initialized is not
  /// registered twice.
  void register() {
    final order = capabilityTables(
      isMail: isMail,
      isBucket: isBucket,
      isAuth: isAuth,
      isApp: app != null,
      isQueue: isQueue,
      isCron: isCron,
    );
    for (final tables in order) {
      registerCapabilityTables(tables: tables, app: app);
    }
  }
}

/// Registers [tables], those of a capability, or the migrations of the
/// project through [app].
///
/// ```dart
/// registerCapabilityTables(tables: SetupTables.cron);
/// ```
@internal
void registerCapabilityTables({required SetupTables tables, void Function()? app}) => switch (tables) {
  SetupTables.mail => SmtpCapability.registerTables(),
  SetupTables.bucket => BucketCapability.registerTables(),
  SetupTables.auth => AuthCapability.registerTables(),
  SetupTables.app => app?.call(),
  SetupTables.queue => QueueCapability.registerTables(),
  SetupTables.cron => CronCapability.registerTables(),
};
