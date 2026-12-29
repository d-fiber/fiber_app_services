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

import 'package:fiber_backend_services/src/cron/cron_client.dart';
import 'package:fiber_backend_services/src/environment/environment.dart';
import 'package:fiber_backend_services/src/queue/queue_client.dart';
import 'package:fiber_backend_services/src/types/models/json_model.dart';
import 'package:fiber_observable/fiber_observable.dart';
import 'package:meta/meta.dart';

/// One capability a scribe server initializes from its environment: how it
/// is initialized, how its background work starts, and how it is disposed
/// of.
///
/// Every capability goes through the same steps in a server: it is
/// initialized when the variable that turns it on is set, its work starts
/// once the database has migrated, and it is disposed of on the way down,
/// after what still uses it. The engine decides which are initialized, in
/// what order, and the order their work starts and they are disposed of
/// (`capabilitiesPlan`); a capability only does each step when
/// `CapabilitiesStartup` tells it to, never called by hand.
///
/// A capability that brings work of its own, such as the queue of the mail
/// or the sweep of `auth`, adds it to the [CapabilitySetup] it is
/// initialized with, so that the queues and the crons, which are
/// initialized after it, run it.
@internal
abstract interface class Capability {
  /// The name of the capability, the owner of the tables it registers,
  /// such as `mail`.
  String get name;

  /// Initializes the capability from what [setup] holds, once the plan of
  /// the engine turns it on, such as the SMS on a server with `SMS_URL`.
  ///
  /// Throws a `ConfigurationError` that names the variable when a variable
  /// it needs is missing or unusable.
  Future<void> initialize(CapabilitySetup setup);

  /// Whether the capability is initialized: `true` once [initialize]
  /// completed, `false` again once [dispose] ran.
  Observable<bool> get isInitialized;

  /// Starts the work the capability runs in the background, once the
  /// database has migrated; does nothing for one that runs none, which the
  /// engine never starts.
  void start();

  /// Disposes of what [initialize] set up, once what uses it has stopped;
  /// does nothing when it was not initialized.
  Future<void> dispose();
}

/// What the capabilities of a server are initialized with: the environment, the
/// number of isolates that share the process, and the queues and crons
/// gathered so far.
///
/// The queues and the crons of the project are given first; each
/// capability initialized then adds its own, so that the queues and the
/// crons, which are initialized last, run all of them.
///
/// ```dart
/// final setup = CapabilitySetup(
///   environment: environment,
///   isolates: 4,
///   queues: server.queues,
///   crons: server.crons,
/// );
/// ```
@internal
final class CapabilitySetup {
  /// The variables of the server.
  final Environment environment;

  /// The number of isolates of the process, among which the pools are
  /// divided.
  final int isolates;

  /// The queues of the project.
  final List<QueueClient<JsonModel>> _projectQueues;

  /// The crons of the project.
  final List<CronClient> _projectCrons;

  /// The queues the capabilities initialized so far brought.
  final List<QueueClient<JsonModel>> _queues = [];

  /// The crons the capabilities initialized so far brought.
  final List<CronClient> _crons = [];

  /// What a server of [isolates] isolates is initialized with, reading
  /// [environment], with the [queues] and the [crons] of the project.
  CapabilitySetup({
    required this.environment,
    required this.isolates,
    List<QueueClient<JsonModel>> queues = const [],
    List<CronClient> crons = const [],
  }) : _projectQueues = queues,
       _projectCrons = crons;

  /// The queues to consume: those the capabilities brought, then those of
  /// the project.
  List<QueueClient<JsonModel>> get queues => List.unmodifiable([..._queues, ..._projectQueues]);

  /// The crons to run: those of the project, then those the capabilities
  /// brought.
  List<CronClient> get crons => List.unmodifiable([..._projectCrons, ..._crons]);

  /// Adds [queue], which a capability brings, to [queues].
  void addQueue(QueueClient<JsonModel> queue) => _queues.add(queue);

  /// Adds [cron], which a capability brings, to [crons].
  void addCron(CronClient cron) => _crons.add(cron);
}
