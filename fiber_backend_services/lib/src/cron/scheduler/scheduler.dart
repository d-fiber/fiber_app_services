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

import 'dart:async';

import 'package:fiber_backend_services/src/cache/cache_store.dart';
import 'package:fiber_backend_services/src/cron/cron_client.dart';
import 'package:fiber_backend_services/src/cron/cron_event.dart';
import 'package:fiber_backend_services/src/cron/report/callback_observer.dart';
import 'package:fiber_backend_services/src/cron/report/cron_news.dart';
import 'package:fiber_backend_services/src/cron/report/cron_observer.dart';
import 'package:fiber_backend_services/src/cron/report/log_observer.dart';
import 'package:fiber_backend_services/src/cron/report/observer_chain.dart';
import 'package:fiber_backend_services/src/cron/report/state_observer.dart';
import 'package:fiber_backend_services/src/cron/run/cron_run.dart';
import 'package:fiber_backend_services/src/cron/run/cron_try.dart';
import 'package:fiber_backend_services/src/cron/run/outcome.dart';
import 'package:fiber_backend_services/src/cron/state/cron_state.dart';
import 'package:fiber_backend_services/src/cron/state/state_store.dart';
import 'package:fiber_backend_services/src/diagnostics/logging/logger.dart';
import 'package:fiber_backend_services/src/engine/services.dart';
import 'package:fiber_backend_services/src/support/failure_log.dart';
import 'package:fiber_backend_services/src/types/errors/programming_error.dart';
import 'package:fiber_backend_services/src/types/scope/system.dart';
import 'package:fiber_backend_services/src/types/values/clock.dart';
import 'package:meta/meta.dart';

/// The loop of the crons on one instance: it knows when each fires next, and
/// starts an occurrence once the fleet agrees it is this instance's.
///
/// Every instance of the server runs the same crons, and each occurrence must
/// run once across the fleet, however many instances there are. No
/// instance is a leader: each runs this loop, computes the same instants, and
/// the locks in Valkey decide which one runs an occurrence. Three guards, each
/// against its own risk:
///
/// | Guard | Reach | Against |
/// | --- | --- | --- |
/// | the occurrence lock | the fleet | two instances reaching the same occurrence together |
/// | the running lease | the fleet | an occurrence starting while the previous one still runs |
/// | the slots | this instance | many crons firing in the same minute and filling the process |
///
/// The loop decides when. It sleeps until the earliest start or retry of
/// its crons, thirty seconds at most, wakes, and for each cron starts what is
/// due: a retry, the latest occurrence, started after checking the pause and
/// taking the occurrence lock; then the try runs, and the observers tell the
/// log, the state and the callbacks how it went. The engine of scribe decides
/// all of it; this class gives it the clock, the locks of the cache, the
/// pauses of the state store, the observers and the work of each cron. It also pauses, resumes and triggers a
/// cron, and reads their states.
///
/// A project never builds one; `CronCapability.initialize` does, and `CronCapability.start` and
/// `CronCapability.dispose` start and stop it. Tests build them directly: two schedulers on the same crons
/// and the same store in memory are two instances, and [tick] runs what is due
/// without starting the loop.
///
/// ```dart
/// final first = await Scheduler.initialize([cleanup]);
/// final second = await Scheduler.initialize([cleanup]);
/// clock.advance(const Duration(minutes: 1));
/// first.tick();
/// second.tick();
/// await Future.wait([first.settled(), second.settled()]); // cleanup ran once
/// ```
final class Scheduler {
  /// How many tries run at once on this instance; the others wait for a slot,
  /// first come first served. 20 unless `CronCapability.initialize` says otherwise.
  final int concurrency;

  /// The longest the loop sleeps, thirty seconds, so that a change of the
  /// clock, a late start or a pause is noticed within that time, and the
  /// running leases are renewed.
  static const Duration maxSleep = Duration(seconds: 30);

  /// The shortest the loop sleeps, so that it never spins on an instant already
  /// past.
  static const Duration minSleep = Duration(milliseconds: 50);

  /// How long a try waits for its observers each time it tells them
  /// something, thirty seconds: enough for the state to be written and a
  /// callback to send an alert, short against the minute of a running lease.
  static const Duration defaultObserverLimit = Duration(seconds: 30);

  /// The observers of every try, in the order they are told: the log, then the
  /// state, then the callbacks, so that a callback that reads the state finds the
  /// try it hears about. A new reader of the tries is one more entry here.
  static const CronObserver _observer = ObserverChain([
    LogObserver(),
    StateObserver(),
    CallbackObserver(),
  ]);

  /// The crons of this instance, in the order they were given.
  final List<CronClient> _crons;

  /// The scheduler in the engine, which decides when each cron runs.
  late final CronHandle _handle;

  /// The runs of the work running, by their number in the engine, which a
  /// stop or a timeout asks to stop.
  final Map<int, CronRun> _runs = {};

  Scheduler._({required List<CronClient> crons, required this.concurrency}) : _crons = List.unmodifiable(crons);

  /// A scheduler for [crons], running at most [concurrency] tries at once on
  /// this instance.
  ///
  /// Each cron is sealed as it is read: its settings can no longer change.
  /// Throws a [DuplicateDeclarationError] when two crons share a name, since
  /// the name is the key of their locks, and an [ArgumentError] for a
  /// [concurrency] under one, which would leave every try waiting for ever.
  static Future<Scheduler> initialize({required List<CronClient> crons, int concurrency = 20}) =>
      initializeObserving(crons: crons, concurrency: concurrency, observerLimit: defaultObserverLimit);

  /// A scheduler for [crons] that waits for its observers [observerLimit] at
  /// most each time it tells them something, for a test of an observer
  /// that never returns.
  @visibleForTesting
  static Future<Scheduler> initializeObserving({
    required List<CronClient> crons,
    required Duration observerLimit,
    int concurrency = 20,
  }) async {
    final scheduler = Scheduler._(crons: crons, concurrency: concurrency);
    try {
      final handle = await CronHandle.initialize(
        _SchedulerHost(scheduler),
        concurrency: concurrency,
        now: Clock.now(),
        observerLimit: observerLimit,
        crons: scheduler._crons
            .map(
              (cron) => CronDeclared(
                name: cron.name,
                schedule: cron.declaredSchedule?.handle,
                timeout: cron.timeLimit,
                retries: cron.retryPolicy?.times ?? 0,
                catchUp: cron.catchUpWindow,
                jitter: cron.jitterMax,
              ),
            )
            .toList(),
      );
      scheduler._handle = scheduler._sealed(handle);
    } on CronRefused catch (refused) {
      scheduler._refuse(refused);
    }
    return scheduler;
  }

  /// Seals every cron and answers [handle].
  CronHandle _sealed(CronHandle handle) {
    for (final cron in _crons) {
      cron.seal();
    }
    return handle;
  }

  /// Throws what [refused] says, sealing the crons up to the one refused
  /// first, as reading them in order does.
  Never _refuse(CronRefused refused) {
    switch (refused.reason) {
      case CronRefusal.concurrency:
        throw ArgumentError.value(concurrency, 'concurrency', 'must be 1 or more');
      case CronRefusal.duplicate:
        throw DuplicateDeclarationError(kind: 'cron', name: _crons[refused.cron].name);
      case CronRefusal.unscheduled || CronRefusal.endless:
        for (var index = 0; index <= refused.cron; index++) {
          _crons[index].seal();
        }
        final cron = _crons[refused.cron];
        if (refused.reason == CronRefusal.unscheduled) cron.scheduled;
        throw StateError('This pattern has no occurrence in 30 years.');
    }
  }

  /// Starts the loop; a second call does nothing.
  ///
  /// `CronCapability.start` calls it once the migrations ran.
  void start() => _handle.start();

  /// Stops the loop, asks the work running to stop, and waits up to [grace] for
  /// it, work past its timeout included.
  ///
  /// A retry not yet started is dropped, and a try that fails now is not
  /// retried. Work still running when [grace] passes keeps running without
  /// being waited for, and its running lease, no longer renewed, expires on
  /// its own within two minutes, the hold of a running lease. `CronCapability.dispose` calls it on `SIGTERM`;
  /// Cloud Run kills the container ten seconds later, hence eight by default.
  Future<void> stop({Duration grace = const Duration(seconds: 8)}) => _handle.stop(grace);

  /// Starts every occurrence and every retry due by now, and answers how many
  /// it started.
  ///
  /// Only the latest due occurrence of each cron starts: those missed while the
  /// loop slept are skipped, not caught up, and the occurrence started is the
  /// one the rest of the fleet is starting too. A retry that the next
  /// occurrence has caught up with is dropped. It also renews the running
  /// leases of this instance.
  ///
  /// The loop calls it at each wake; a test calls it after moving the clock:
  ///
  /// ```dart
  /// clock.advance(const Duration(minutes: 1));
  /// expect(scheduler.tick(), 1);
  /// await scheduler.settled();
  /// ```
  int tick() => _handle.tick(Clock.now());

  /// Waits for every occurrence started so far to end or time out, for a test
  /// that checks what the work did.
  ///
  /// Work past its timeout is not waited for, so that this future completes
  /// within the timeouts of the crons even for work that never ends; its slot
  /// and lease stay taken until it does.
  Future<void> settled() => _handle.settled();

  /// The state of each cron, as the fleet last wrote it, in the order they were
  /// given, read in one round trip.
  ///
  /// `CronCapability.states()` calls it; see [CronState] for what each field says.
  Future<List<CronState>> states() async {
    final stored = await StateStore.current.keys(_crons.map((cron) => cron.name).toList()).get();
    final views = _handle.view(
      Clock.now(),
      stored.map((state) => CronStored(isPaused: state.isPaused, last: state.lastOccurrence)).toList(),
    );
    return [
      for (var index = 0; index < _crons.length; index++)
        stored[index].stateOf(
          name: _crons[index].name,
          next: views[index].next,
          isOverdue: views[index].isOverdue,
        ),
    ];
  }

  /// Pauses [cron] across the fleet: its occurrences and retries are skipped
  /// until [resume], and the work running goes on.
  ///
  /// ```dart
  /// await scheduler.pause(digest);
  /// ```
  ///
  /// Throws an [ArgumentError] for a cron this scheduler was not given.
  Future<void> pause(CronClient cron) => StateStore.current.pause(_crons[_indexOf(cron)].name);

  /// Resumes [cron] across the fleet, from its next occurrence; the
  /// occurrences skipped while it was paused are not caught up.
  ///
  /// Throws an [ArgumentError] for a cron this scheduler was not given.
  Future<void> resume(CronClient cron) => StateStore.current.resume(_crons[_indexOf(cron)].name);

  /// Runs [cron] now, on this instance, paused or not, and answers once its
  /// try ends whether it ran.
  ///
  /// The try is given the instant it starts as its occurrence, and does not run
  /// while the previous one still runs, here or elsewhere: it answers false
  /// then. It takes no occurrence lock, since a single call asks for it.
  ///
  /// ```dart
  /// final ran = await scheduler.trigger(nightlyReport);
  /// ```
  ///
  /// Throws an [ArgumentError] for a cron this scheduler was not given.
  Future<bool> trigger(CronClient cron) => _handle.trigger(cron: _indexOf(cron), now: Clock.now());

  /// The cron named [name] among those of this scheduler, which
  /// [CronKey.get] reads.
  ///
  /// It is the way from a name received as text, in the path of an admin
  /// route, to the cron the other methods take.
  ///
  /// ```dart
  /// final cron = scheduler.key('daily-digest').get();
  /// if (cron != null) await scheduler.pause(cron);
  /// ```
  CronKey key(String name) => CronKey._(scheduler: this, name: name);

  /// The cron named [name], or null when none has it.
  CronClient? _find(String name) {
    for (final cron in _crons) {
      if (cron.name == name) return cron;
    }
    return null;
  }

  /// The place of [cron] among the crons of this scheduler.
  ///
  /// Throws an [ArgumentError] when this scheduler was not given [cron], a
  /// cron declared but left out of the list given to `CronCapability.initialize`.
  int _indexOf(CronClient cron) {
    for (var index = 0; index < _crons.length; index++) {
      if (identical(_crons[index], cron)) return index;
    }
    throw ArgumentError.value(cron.name, 'cron', 'was not given to CronCapability.initialize');
  }
}

/// What the engine asks of the scheduler: the clock, the locks in the
/// cache, the pauses in the state store, the observers and the work of each
/// cron.
final class _SchedulerHost implements CronHost {
  /// The scheduler served.
  final Scheduler _scheduler;

  /// The host of [_scheduler].
  const _SchedulerHost(this._scheduler);

  @override
  DateTime now() => Clock.now();

  @override
  Future<bool> claim({required String key, required String token, required Duration hold}) =>
      CacheStore.current.claim(key: key, token: token, hold: hold);

  @override
  Future<bool> extend({required String key, required String token, required Duration hold}) =>
      CacheStore.current.extend(key: key, token: token, hold: hold);

  @override
  Future<void> release({required String key, required String token}) =>
      CacheStore.current.release(key: key, token: token);

  @override
  Future<bool> isPaused(int cron) => StateStore.current.isPaused(_scheduler._crons[cron].name);

  @override
  Future<void> hear(CronHeard news) => Scheduler._observer.hear(_news(news));

  @override
  Future<void> work({required int run, required int cron, required DateTime occurrence, required int attempt}) async {
    final client = _scheduler._crons[cron];
    final running = CronRun(
      system: System.trusted('cron:${client.name}'),
      occurrence: occurrence,
      attempt: attempt,
    );
    _scheduler._runs[run] = running;
    try {
      await Future.sync(() => client.work(running));
    } finally {
      _scheduler._runs.remove(run);
    }
  }

  @override
  void cancel(int run) => _scheduler._runs[run]?.cancel();

  @override
  void log(CronLine line) {
    final logger = Logger(line.scope);
    switch (line.level) {
      case CronLevel.info:
        logger.info(message: line.message, fields: line.fields);
      case CronLevel.warning:
        logger.warning(message: line.message, fields: line.fields);
      case CronLevel.error:
        logger.error(message: line.message, fields: line.fields, error: line.error, stackTrace: line.stackTrace);
      case CronLevel.failure:
        logger.failure(
          line.message,
          line.fields,
          line.error ?? StateError(line.message),
          line.stackTrace ?? StackTrace.empty,
        );
    }
  }

  /// The news of the observers that [heard] tells.
  CronNews _news(CronHeard heard) {
    final attempt = CronTry(cron: _scheduler._crons[heard.cron], occurrence: heard.occurrence, number: heard.attempt);
    switch (heard.kind) {
      case CronHeardKind.started:
        return TryStarted(attempt, heard.at!);
      case CronHeardKind.skipped:
        return TrySkipped(
          attempt,
          CronSkip.values[heard.skip!],
          error: heard.error,
          stackTrace: heard.stackTrace,
        );
      case CronHeardKind.retried || CronHeardKind.ended:
        final startedAt = heard.startedAt!;
        final endedAt = heard.endedAt!;
        final outcome = switch (heard.end!) {
          CronEnd.succeeded => Succeeded(startedAt: startedAt, endedAt: endedAt),
          CronEnd.timedOut => TimedOut(startedAt: startedAt, endedAt: endedAt),
          CronEnd.failed => Failed(
            error: heard.error!,
            stackTrace: heard.stackTrace ?? StackTrace.empty,
            startedAt: startedAt,
            endedAt: endedAt,
          ),
        };
        if (heard.kind == CronHeardKind.retried && outcome is Failed) {
          return TryRetried(attempt, outcome, heard.retryAt!);
        }
        return TryEnded(attempt, outcome);
    }
  }
}

/// The cron of a [Scheduler] under one name, as [Scheduler.key] selects it.
final class CronKey {
  /// The scheduler the cron belongs to.
  final Scheduler _scheduler;

  /// The name of the cron.
  final String _name;

  /// The cron of `scheduler` named `name`.
  CronKey._({required this._scheduler, required this._name});

  /// The cron, or null when none has the name: the null forces the caller
  /// to answer an unknown name.
  CronClient? get() => _scheduler._find(_name);
}
