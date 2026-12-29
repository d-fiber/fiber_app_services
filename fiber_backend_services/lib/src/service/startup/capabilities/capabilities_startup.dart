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

import 'package:fiber_backend_services/src/database/database_capability.dart';
import 'package:fiber_backend_services/src/engine/kit.dart'
    show
        InitializeCapabilityStep,
        InitializedCapabilities,
        MigrateStep,
        RegisterModelsStep,
        RegisterTablesStep,
        capabilitiesPlan;
import 'package:fiber_backend_services/src/environment/environment.dart';
import 'package:fiber_backend_services/src/service/startup/capabilities/capability.dart';
import 'package:fiber_backend_services/src/service/startup/capabilities/capability_migrations.dart';
import 'package:fiber_backend_services/src/service/startup/capabilities/project_capabilities.dart';
import 'package:fiber_backend_services/src/service/startup/capabilities/server_capabilities.dart';
import 'package:fiber_observable/fiber_observable.dart';
import 'package:meta/meta.dart';

/// The setup of the capabilities of a project, before its services, and
/// their disposal, after them.
///
/// The services read the database, the cache, the queues and the files
/// from their first `initialize()`, so the capabilities are initialized
/// first, from the variables of the environment, and disposed of last.
/// `Services.initialize()` and `Services.dispose()` run them through
/// `ServicesStartup`; a server or a test never calls them alone.
///
/// The engine decides the setup from what the environment turns on and
/// what the project declares (`capabilitiesPlan`), and keeps what was
/// initialized, so that their work starts in the order they were
/// initialized and they are disposed of in the reverse one; this class runs
/// each step.
///
/// ```dart
/// await CapabilitiesStartup.initialize(const ProjectCapabilities(), isolates: 1);
/// // create the services
/// CapabilitiesStartup.start();
/// // serve
/// await CapabilitiesStartup.dispose();
/// ```
@internal
abstract final class CapabilitiesStartup {
  /// What [initialize] initialized, kept by the engine.
  static final InitializedCapabilities _opened = InitializedCapabilities();

  /// The capabilities [initialize] initialized from, by the capability the
  /// engine names.
  static List<Capability> _capabilities = serverCapabilities();
  static final ObservableBoolean _isInitialized = ObservableBoolean();

  /// Whether the capabilities are initialized: `true` once [initialize]
  /// completed, `false` again once [dispose] ran.
  static Observable<bool> get isInitialized => _isInitialized.observable();

  /// Initializes the capabilities the environment configures, with what [project]
  /// declares, for a process of [isolates] isolates that share the pools.
  ///
  /// It reads `Environment.current`, which the server sets; a test or a
  /// script that set none reads the variables of the process.
  ///
  /// It initializes Valkey, the database, the mail, the SMS, the storage and
  /// `auth`, registers the models, the tables of the capabilities and the
  /// migrations of the project, initializes the queues and the crons, then
  /// migrates the database. The work of the capabilities waits for [start],
  /// so that no job nor cron runs before the services it reads exist.
  ///
  /// Throws a `ConfigurationError` that names the variable when a variable
  /// a capability needs is missing or unusable.
  static Future<void> initialize(ProjectCapabilities project, {required int isolates}) async {
    if (!Environment.isCurrentSet) Environment.current = Environment.withFile(file: const {});
    final environment = Environment.current;
    final setup = CapabilitySetup(
      environment: environment,
      isolates: isolates,
      queues: project.queues,
      crons: project.crons,
    );
    final capabilities = _capabilities = serverCapabilities(roles: project.roles, realtimes: project.realtimes);
    final steps = capabilitiesPlan(
      isMailOn: environment.get<String?>('MAIL_URL') != null,
      isSmsOn: environment.get<String?>('SMS_URL') != null,
      isBucketOn: environment.get<String?>('BUCKET_URL') != null,
      isRoleDeclared: project.roles.isNotEmpty,
      isQueueDeclared: project.queues.isNotEmpty,
      isCronDeclared: project.crons.isNotEmpty,
      isModelDeclared: project.registerModels != null,
      isMigrationDeclared: project.registerMigrations != null,
    );
    for (final step in steps) {
      switch (step) {
        case InitializeCapabilityStep(:final capability):
          await capabilities[capability.index].initialize(setup);
          _opened.record(capability);
        case RegisterModelsStep():
          project.registerModels?.call();
        case RegisterTablesStep(:final tables):
          registerCapabilityTables(tables: tables, app: project.registerMigrations);
        case MigrateStep():
          await DatabaseCapability.migrate();
      }
    }
    _isInitialized.set(true);
  }

  /// Starts the work of each capability [initialize] initialized, in the
  /// order they were initialized: the listening of the database, the consumers of the queues
  /// and the crons.
  static void start() {
    for (final capability in _opened.starts()) {
      _capabilities[capability.index].start();
    }
  }

  /// Disposes of every capability [initialize] initialized, the last
  /// initialized first, so that each is disposed of once what uses it is:
  /// the crons, then the queues, whose last jobs may still send an email,
  /// and Valkey last.
  ///
  /// A capability a test initialized by hand stays initialized; nothing
  /// happens when [initialize] initialized nothing.
  static Future<void> dispose() async {
    for (final capability in _opened.disposals()) {
      await _capabilities[capability.index].dispose();
    }
    _isInitialized.set(false);
  }
}
