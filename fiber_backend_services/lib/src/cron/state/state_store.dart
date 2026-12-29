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

import 'package:fiber_backend_services/src/cron/run/cron_status.dart';
import 'package:fiber_backend_services/src/cron/run/cron_try.dart';
import 'package:fiber_backend_services/src/cron/run/outcome.dart';
import 'package:fiber_backend_services/src/cron/state/cache_state_store.dart';
import 'package:fiber_backend_services/src/cron/state/stored_state.dart';
import 'package:fiber_backend_services/src/diagnostics/logging/logger.dart';
import 'package:fiber_backend_services/src/engine/kit.dart' as kit;
import 'package:fiber_backend_services/src/support/failure_log.dart';

/// The logger of the crons, whose lines carry the scope `cron`.
const Logger _log = Logger('cron');

/// Where the fleet keeps what it knows of each cron: its last try, its last
/// success, and its pause.
///
/// The state must be readable by every instance, whichever ran the try, and
/// the pause must hold across the fleet and across restarts. A pause is a
/// decision a person took, and a project that moves to another host with a
/// dump of its database must find its paused crons still paused.
///
/// Two stores keep it. `PostgresStateStore` writes one row per cron in
/// `__cron_state__`, which leaves with the data: it is the one of a server,
/// which always has a database. `CacheStateStore` writes three keys per
/// cron in the store of the cache, for crons opened without a database, a
/// test for one. `CronCapability.initialize` sets [current]; the observer of the
/// state writes through it, and `Scheduler` reads and pauses through it.
///
/// ```dart
/// await StateStore.current.started(attempt: attempt, at: Clock.now());
/// await StateStore.current.ended(attempt: attempt, outcome: outcome);
/// final stored = await StateStore.current.keys(['auth-sweep', 'nightly-report']).get();
/// ```
abstract interface class StateStore {
  /// The store the crons of this process use, [CacheStateStore] until
  /// `CronCapability.initialize` says otherwise.
  static StateStore current = const CacheStateStore();

  /// Records that [attempt] started at [at], which `CronState.lastStatus` then
  /// shows as running.
  Future<void> started({required CronTry attempt, required DateTime at});

  /// Records how [attempt] ended, in [outcome], and the success when it
  /// succeeded, in one round trip.
  ///
  /// Only the type of what it threw is kept: a message may carry a secret, and
  /// the state is there to be shown.
  Future<void> ended({required CronTry attempt, required Outcome outcome});

  /// Pauses the cron [name] across the fleet, until [resume].
  Future<void> pause(String name);

  /// Resumes the cron [name] across the fleet; a cron not paused stays as it
  /// is.
  Future<void> resume(String name);

  /// Whether the cron [name] is paused, read before each occurrence and each
  /// retry.
  Future<bool> isPaused(String name);

  /// The states of the crons [names], which [StoredStates.get] reads.
  StoredStates keys(List<String> names);

  /// The JSON of [attempt] started at [at], as both stores keep a last
  /// try. Written here rather than by the engine: one call of the engine
  /// costs more than this.
  ///
  /// ```dart
  /// StateStore.startedJson(attempt: attempt, at: at); // {"occurrence":...,"status":"running",...}
  /// ```
  static String startedJson({required CronTry attempt, required DateTime at}) => jsonEncode({
    'occurrence': attempt.occurrence.toIso8601String(),
    'attempt': attempt.number,
    'status': CronStatus.running.name,
    'started_at': at.toIso8601String(),
  });

  /// What both stores keep of [attempt] that ended with [outcome]: the JSON
  /// of the last try, with how long it ran and the type of what it threw,
  /// and the instant of its success when it succeeded.
  ///
  /// ```dart
  /// final kept = StateStore.endedTexts(attempt: attempt, outcome: outcome);
  /// await sql(statements.ended, [name, kept.json, kept.success]);
  /// ```
  static kit.CronTryEndedTexts endedTexts({required CronTry attempt, required Outcome outcome}) => kit.cronTryEnded(
    occurrence: attempt.occurrence,
    attempt: attempt.number,
    status: outcome.status.index,
    startedAt: outcome.startedAt,
    endedAt: outcome.endedAt,
    error: switch (outcome.error) {
      null => null,
      final error => '${error.runtimeType}',
    },
  );

  /// The states [kept] hold, in their order, read by the kit in one call.
  ///
  /// A state that cannot be read, a JSON written by hand or broken, reads
  /// as one no try was recorded for, with its pause, and is logged as
  /// `state not read`.
  static List<StoredState> decoded(List<KeptState> kept) {
    final readings = kit.readCronStates(
      kept.map((state) => kit.CronStoredTexts(lastTry: state.lastTry, lastSuccess: state.lastSuccess)).toList(),
    );
    return [
      for (var index = 0; index < kept.length; index++)
        switch (readings[index]) {
          final kit.CronStateRead read => StoredState.read(read: read, isPaused: kept[index].isPaused),
          kit.CronStateUnread(:final reason) => _unread(kept: kept[index], reason: reason),
        },
    ];
  }

  /// The empty state of [kept], whose texts did not read for [reason],
  /// logged.
  static StoredState _unread({required KeptState kept, required String reason}) {
    _log.failure('state not read', {'cron': kept.name}, FormatException(reason), StackTrace.empty);
    return StoredState.empty(kept.isPaused);
  }
}

/// What a store kept of one cron before it is read: the JSON of its last
/// try, the instant of its last success and its pause.
///
/// ```dart
/// final kept = KeptState(name: 'auth-sweep', lastTry: json, lastSuccess: null, isPaused: false);
/// ```
final class KeptState {
  /// The name of the cron.
  final String name;

  /// The JSON of its last try, or null.
  final String? lastTry;

  /// The instant of its last success, or null.
  final String? lastSuccess;

  /// Whether it is paused.
  final bool isPaused;

  /// The texts of the cron [name].
  const KeptState({required this.name, required this.lastTry, required this.lastSuccess, required this.isPaused});
}

/// The states of some crons of a [StateStore], as [StateStore.keys] selects
/// them.
final class StoredStates {
  /// What [get] runs.
  final Future<List<StoredState>> Function() _read;

  /// The states [read] reads.
  StoredStates(Future<List<StoredState>> Function() read) : _read = read;

  /// What the store holds about each of the crons, in one round trip, in
  /// the order they were named.
  ///
  /// A cron whose last try or last success cannot be decoded, a JSON written
  /// by hand or broken, reads as one no try was recorded for,
  /// with its pause, and is logged as `state not read`: one bad value never
  /// hides the states of the other crons.
  ///
  /// Throws what the store throws when it does not answer.
  Future<List<StoredState>> get() => _read();
}
