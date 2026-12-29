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

import 'package:fiber_backend_services/src/engine/kit/call/call.dart';

/// The operations of `engine_kit::service::ops` this file calls.
abstract final class _Op {
  /// `CAPABILITIES_PLAN`.
  static const int plan = 0x2301;

  /// `CAPABILITIES_TABLES`.
  static const int tables = 0x2302;

  /// `CAPABILITIES_NEW`.
  static const int create = 0x2303;

  /// `CAPABILITIES_INITIALIZED`.
  static const int initialized = 0x2304;

  /// `CAPABILITIES_STARTS`.
  static const int starts = 0x2305;

  /// `CAPABILITIES_DISPOSALS`.
  static const int disposals = 0x2306;
}

/// A capability a server initializes, in the order they initialize.
enum SetupCapability {
  /// Valkey, with the rate limits and the cache that read it.
  valkey,

  /// The database.
  database,

  /// The mail, turned on by `MAIL_URL`.
  mail,

  /// The SMS, turned on by `SMS_URL`.
  sms,

  /// The storage, turned on by `BUCKET_URL`.
  bucket,

  /// `auth`, for a project that declares a role.
  auth,

  /// The queues.
  queue,

  /// The crons.
  cron,
}

/// The tables a capability registers, and the migrations of the project,
/// in the order they register.
enum SetupTables {
  /// The suppression list of the mail.
  mail,

  /// The index of the storage.
  bucket,

  /// The accounts of `auth`.
  auth,

  /// The migrations of the project, under `app`.
  app,

  /// The outbox of the queues.
  queue,

  /// The pauses and last runs of the crons.
  cron,
}

/// A step of the setup of a server, which [capabilitiesPlan] gives.
sealed class SetupStep {
  /// A step.
  const SetupStep();
}

/// Initializes [capability].
final class InitializeCapabilityStep extends SetupStep {
  /// The capability to initialize.
  final SetupCapability capability;

  /// The setup of [capability].
  const InitializeCapabilityStep(this.capability);
}

/// Registers the models of the project.
final class RegisterModelsStep extends SetupStep {
  /// The registration of the models.
  const RegisterModelsStep();
}

/// Registers [tables].
final class RegisterTablesStep extends SetupStep {
  /// The tables to register.
  final SetupTables tables;

  /// The registration of [tables].
  const RegisterTablesStep(this.tables);
}

/// Migrates the database.
final class MigrateStep extends SetupStep {
  /// The migration.
  const MigrateStep();
}

/// The whole setup of a server, in order, from what turns each
/// capability on: [isMailOn] when `MAIL_URL` is set, [isSmsOn] when
/// `SMS_URL` is, [isBucketOn] when `BUCKET_URL` is, and what the project
/// declares, a role, a queue, a cron, models and migrations.
///
/// Valkey and the database are always initialized; the queues when the
/// project, the mail or the SMS brings one, the crons when the project, the
/// storage or `auth` brings one; the database migrates last.
///
/// ```dart
/// final steps = capabilitiesPlan(isMailOn: true);
/// (steps[2] as InitializeCapabilityStep).capability; // SetupCapability.mail
/// ```
List<SetupStep> capabilitiesPlan({
  bool isMailOn = false,
  bool isSmsOn = false,
  bool isBucketOn = false,
  bool isRoleDeclared = false,
  bool isQueueDeclared = false,
  bool isCronDeclared = false,
  bool isModelDeclared = false,
  bool isMigrationDeclared = false,
}) {
  final answer = kitCall(
    op: _Op.plan,
    write: (arguments) {
      for (final isOn in [
        isMailOn,
        isSmsOn,
        isBucketOn,
        isRoleDeclared,
        isQueueDeclared,
        isCronDeclared,
        isModelDeclared,
        isMigrationDeclared,
      ]) {
        arguments.u8(isOn ? 1 : 0);
      }
    },
  );
  return List.unmodifiable(answer.bytes().map(_step));
}

/// The tables a server registers, in order: those of the mail, the
/// storage and `auth`, the migrations of the project, then those of the
/// queues and the crons, each when its flag is set.
///
/// ```dart
/// capabilityTables(isApp: true, isCron: true); // [SetupTables.app, SetupTables.cron]
/// ```
List<SetupTables> capabilityTables({
  bool isMail = false,
  bool isBucket = false,
  bool isAuth = false,
  bool isApp = false,
  bool isQueue = false,
  bool isCron = false,
}) {
  final answer = kitCall(
    op: _Op.tables,
    write: (arguments) {
      for (final isOn in [isMail, isBucket, isAuth, isApp, isQueue, isCron]) {
        arguments.u8(isOn ? 1 : 0);
      }
    },
  );
  return List.unmodifiable(answer.bytes().map((code) => SetupTables.values[code - 0x20]));
}

/// The step of the byte [code].
SetupStep _step(int code) => switch (code) {
  < 0x08 => InitializeCapabilityStep(SetupCapability.values[code]),
  0x10 => const RegisterModelsStep(),
  >= 0x20 && < 0x26 => RegisterTablesStep(SetupTables.values[code - 0x20]),
  0x30 => const MigrateStep(),
  _ => throw StateError('$code is not a step of a setup'),
};

/// The capabilities a server initialized, kept by the engine: their work
/// starts in the order they were initialized, and they are disposed of the
/// last initialized first, once.
///
/// ```dart
/// final initialized = InitializedCapabilities()
///   ..record(SetupCapability.valkey)
///   ..record(SetupCapability.database);
/// initialized.starts(); // [SetupCapability.database]
/// initialized.disposals(); // [SetupCapability.database, SetupCapability.valkey]
/// ```
final class InitializedCapabilities {
  /// The handle of the record in the engine.
  final int _handle;

  /// An empty record.
  factory InitializedCapabilities() => InitializedCapabilities._(kitCall(op: _Op.create, write: (_) {}).u64());

  InitializedCapabilities._(this._handle) {
    kitHandles.attach(this, _handle);
  }

  /// Records that [capability] is initialized.
  void record(SetupCapability capability) => kitCall(
    op: _Op.initialized,
    write: (arguments) => arguments
      ..u64(_handle)
      ..u8(capability.index),
  );

  /// The capabilities whose work starts, the database, the queues and the
  /// crons, in the order they were initialized.
  List<SetupCapability> starts() => _capabilities(_Op.starts);

  /// The capabilities to dispose of, the last initialized first, then
  /// forgotten.
  List<SetupCapability> disposals() => _capabilities(_Op.disposals);

  /// The capabilities [op] answers.
  List<SetupCapability> _capabilities(int op) {
    final answer = kitCall(op: op, write: (arguments) => arguments.u64(_handle));
    return List.unmodifiable(answer.bytes().map((code) => SetupCapability.values[code]));
  }
}
