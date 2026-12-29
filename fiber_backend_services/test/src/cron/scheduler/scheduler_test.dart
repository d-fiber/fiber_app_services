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

import 'package:fiber_backend_services/capabilities.dart';
import 'package:fiber_backend_services/src/cron/run/cron_retry.dart';
import 'package:fiber_backend_services/src/engine/kit.dart' show jitteredStart;
import 'package:fiber_backend_services/types.dart';
import 'package:test/test.dart';

import '../support/cron_harness.dart';
import '../support/stores.dart';

void main() {
  final harness = useCronHarness();

  test(
    'runs an occurrence once when two instances reach it together',
    () async {
      var runs = 0;
      final cron = everyMinute(name: 'cleanup', work: () async => runs++);
      final first = await Scheduler.initialize(crons: [cron]);
      final second = await Scheduler.initialize(crons: [cron]);
      harness.clock.advance(const Duration(seconds: 30));
      first.tick();
      second.tick();
      await Future.wait([first.settled(), second.settled()]);
      expect(runs, 1);
    },
  );

  test('does not run an occurrence again on a slower instance', () async {
    var runs = 0;
    final cron = everyMinute(name: 'report', work: () async => runs++);
    final fast = await Scheduler.initialize(crons: [cron]);
    final slow = await Scheduler.initialize(crons: [cron]);
    harness.clock.advance(const Duration(seconds: 30));
    fast.tick();
    await fast.settled();
    harness.clock.advance(const Duration(seconds: 20));
    slow.tick();
    await slow.settled();
    expect(runs, 1);
  });

  test(
    'refuses fewer than one place, which would never let a try in',
    () => expectLater(() => Scheduler.initialize(crons: const [], concurrency: 0), throwsArgumentError),
  );

  test('runs nothing before the first occurrence', () async {
    var runs = 0;
    final scheduler = await Scheduler.initialize(
      crons: [everyMinute(name: 'early', work: () async => runs++)],
    );
    expect(scheduler.tick(), 0);
    expect(runs, 0);
  });

  test('skips the occurrences missed while nothing ran', () async {
    var runs = 0;
    final scheduler = await Scheduler.initialize(
      crons: [everyMinute(name: 'sleepy', work: () async => runs++)],
    );
    harness.clock.advance(const Duration(minutes: 3));
    scheduler.tick();
    await scheduler.settled();
    expect(runs, 1);
    expect(scheduler.tick(), 0);
  });

  test(
    'starts the current occurrence after falling behind, not a stale one',
    () async {
      var runs = 0;
      final cron = everyMinute(name: 'catch-up', work: () async => runs++);
      final first = await Scheduler.initialize(crons: [cron]);
      final behind = await Scheduler.initialize(crons: [cron]);
      harness.clock.advance(const Duration(seconds: 30));
      first.tick();
      await first.settled();
      harness.clock.advance(const Duration(minutes: 1));
      behind.tick();
      await behind.settled();
      expect(runs, 2);
    },
  );

  test('stops its loop without waiting for the next occurrence', () async {
    Clock.reset();
    final scheduler =
        await Scheduler.initialize(
            crons: [everyMinute(name: 'idle', work: () async {})],
          )
          ..start();
    final stopwatch = Stopwatch()..start();
    await scheduler.stop();
    expect(stopwatch.elapsed, lessThan(const Duration(seconds: 1)));
  });

  test(
    'runs the next occurrence after a failed one, and logs the failure',
    () async {
      var runs = 0;
      final scheduler = await Scheduler.initialize(
        crons: [
          everyMinute(
            name: 'fragile',
            work: () async {
              runs++;
              if (runs == 1) throw StateError('broken');
            },
          ),
        ],
      );
      harness.clock.advance(const Duration(seconds: 30));
      scheduler.tick();
      await scheduler.settled();
      harness.clock.advance(const Duration(minutes: 1));
      scheduler.tick();
      await scheduler.settled();
      expect(runs, 2);
      expect(
        harness.log.entries.where((e) => e['severity'] == 'ERROR'),
        hasLength(1),
      );
    },
  );

  test(
    'skips an occurrence when the lock store fails, instead of stopping',
    () async {
      CacheStore.use(LocklessStore());
      var runs = 0;
      final scheduler = await Scheduler.initialize(
        crons: [everyMinute(name: 'unlucky', work: () async => runs++)],
      );
      harness.clock.advance(const Duration(seconds: 30));
      scheduler.tick();
      await scheduler.settled();
      expect(runs, 0);
      expect(
        harness.messages,
        contains('occurrence skipped, the lock could not be taken'),
      );
    },
  );

  test(
    'skips an occurrence when the lock store throws an Error, logged with '
    'its trace',
    () async {
      CacheStore.use(LocklessStore(clientClosed));
      var runs = 0;
      final scheduler = await Scheduler.initialize(
        crons: [everyMinute(name: 'closed', work: () async => runs++)],
      );
      harness.clock.advance(const Duration(seconds: 30));
      scheduler.tick();
      await scheduler.settled();
      expect(runs, 0);
      final skip = harness.log.entries.singleWhere(
        (e) => e['message'] == 'occurrence skipped, the lock could not be taken',
      );
      expect(skip['severity'], 'ERROR', reason: 'an Error is a fault');
      expect(skip['stack_trace'], isNotNull);
    },
  );

  test(
    'skips an occurrence when its pause cannot be read, rather than run it',
    () async {
      CacheStore.use(PauselessStore());
      var runs = 0;
      final scheduler = await Scheduler.initialize(
        crons: [everyMinute(name: 'unread', work: () async => runs++)],
      );
      harness.clock.advance(const Duration(seconds: 30));
      scheduler.tick();
      await scheduler.settled();
      expect(runs, 0);
      final skip = harness.log.entries.singleWhere(
        (e) => e['message'] == 'occurrence skipped, the pause could not be read',
      );
      expect(skip['severity'], 'WARNING');
      expect(skip['reason'], contains('store down'));
    },
  );

  test(
    'runs the next occurrence when the running lock release throws an Error',
    () async {
      CacheStore.use(UnreleasableStore(clientClosed));
      var runs = 0;
      final scheduler = await Scheduler.initialize(
        crons: [
          everyMinute(name: 'sticky', work: () async => runs++),
        ],
      );
      harness.clock.advance(const Duration(seconds: 30));
      scheduler.tick();
      await scheduler.settled();
      expect(
        harness.log.entries.singleWhere(
          (e) => e['message'] == 'running lock not released, it expires on its own',
        )['severity'],
        'ERROR',
      );
      harness.clock.advance(const Duration(minutes: 2));
      scheduler.tick();
      await scheduler.settled();
      expect(runs, 2, reason: 'nothing of the first try is left running here');
    },
  );

  test(
    'gives the work the occurrence and a proof named after its cron',
    () async {
      CronRun? seen;
      final scheduler = await Scheduler.initialize(
        crons: [
          CronClientBuilder('witness')
            ..schedule(Schedule.every(const Duration(minutes: 1)))
            ..run(
              (
                run,
              ) async => seen = run,
            ),
        ],
      );
      harness.clock.advance(const Duration(minutes: 2, seconds: 10));
      scheduler.tick();
      await scheduler.settled();
      expect(seen?.occurrence, DateTime.utc(2026, 10, 1, 9, 2));
      expect(seen?.system.origin, 'cron:witness');
    },
  );

  group('catch-up', () {
    CronClientBuilder nightly(void Function() run) => CronClientBuilder('nightly')
      ..schedule(Schedule.daily(times: const [TimeOfDay(hour: 3)]))
      ..run((_) async => run());

    test(
      'runs, on start, the occurrence of its window the fleet missed',
      () async {
        harness.clock.advance(const Duration(hours: 18, minutes: 5));
        var runs = 0;
        final scheduler =
            await Scheduler.initialize(
                crons: [
                  nightly(() => runs++)..catchUp(const Duration(minutes: 15)),
                ],
              )
              ..tick();
        await scheduler.settled();
        expect(runs, 1);
        expect(scheduler.tick(), 0, reason: 'only the missed occurrence runs');
      },
    );

    test('runs no occurrence another instance ran', () async {
      var runs = 0;
      harness.clock.advance(
        const Duration(hours: 17, minutes: 59, seconds: 30),
      );
      final earlier = await Scheduler.initialize(crons: [nightly(() => runs++)]);
      harness.clock.advance(const Duration(seconds: 30));
      earlier.tick();
      await earlier.settled();
      harness.clock.advance(const Duration(minutes: 5));
      final restarted =
          await Scheduler.initialize(
              crons: [
                nightly(() => runs++)..catchUp(const Duration(minutes: 15)),
              ],
            )
            ..tick();
      await restarted.settled();
      expect(runs, 1);
    });

    test('runs nothing missed before its window, nor without one', () async {
      harness.clock.advance(const Duration(hours: 18, minutes: 20));
      var runs = 0;
      final late = await Scheduler.initialize(
        crons: [
          nightly(() => runs++)..catchUp(const Duration(minutes: 15)),
        ],
      );
      final plain = await Scheduler.initialize(
        crons: [
          CronClientBuilder('plain')
            ..schedule(Schedule.daily(times: const [TimeOfDay(hour: 3, minute: 15)]))
            ..run((_) async => runs++),
        ],
      );
      expect(late.tick() + plain.tick(), 0);
      expect(runs, 0);
    });
  });

  group('jitter', () {
    CronClient spread({required String name, required List<DateTime> starts}) => CronClientBuilder(name)
      ..schedule(Schedule.every(const Duration(hours: 1)))
      ..run((_) async => starts.add(Clock.now()))
      ..jitter(const Duration(minutes: 10));

    Future<void> walk({required List<Scheduler> schedulers, required Duration span}) async {
      for (var elapsed = Duration.zero; elapsed < span; elapsed += const Duration(seconds: 5)) {
        for (final scheduler in schedulers) {
          scheduler.tick();
          await scheduler.settled();
        }
        harness.clock.advance(const Duration(seconds: 5));
      }
    }

    test(
      'starts each occurrence once, within its jitter, on every instance alike',
      () async {
        final starts = <DateTime>[];
        final cron = spread(name: 'hourly-report', starts: starts);
        final instances = [
          await Scheduler.initialize(crons: [cron]),
          await Scheduler.initialize(crons: [cron]),
        ];
        harness.clock.advance(const Duration(minutes: 59, seconds: 30));
        await walk(schedulers: instances, span: const Duration(minutes: 11));
        expect(starts, hasLength(1));
        expect(
          starts.single.difference(DateTime.utc(2026, 10, 1, 10)),
          allOf(
            greaterThanOrEqualTo(Duration.zero),
            lessThan(const Duration(minutes: 10)),
          ),
        );
      },
    );

    test('draws the same delay for an occurrence on every instance', () {
      final occurrence = DateTime.utc(2026, 10, 1, 10);
      final delays = {
        for (var instance = 0; instance < 3; instance++)
          jitteredStart(
            name: 'hourly-report',
            max: const Duration(minutes: 10),
            occurrence: occurrence,
            following: occurrence.add(const Duration(hours: 1)),
          ),
      };
      expect(delays, hasLength(1));
      expect(delays.single, isNot(occurrence));
    });

    test('starts crons sharing an instant apart', () async {
      final starts = <DateTime>[];
      final scheduler = await Scheduler.initialize(
        crons: [
          'alpha',
          'bravo',
          'charlie',
          'delta',
          'echo',
        ].map((name) => spread(name: name, starts: starts)).toList(),
      );
      harness.clock.advance(const Duration(minutes: 59, seconds: 30));
      await walk(schedulers: [scheduler], span: const Duration(minutes: 11));
      expect(starts, hasLength(5));
      expect(starts.toSet().length, greaterThan(1));
    });

    test('keeps the delay below the time to the next occurrence', () async {
      final starts = <DateTime>[];
      final scheduler = await Scheduler.initialize(
        crons: [
          CronClientBuilder('frequent')
            ..schedule(Schedule.every(const Duration(minutes: 1)))
            ..run(
              (
                _,
              ) async => starts.add(Clock.now()),
            )
            ..jitter(const Duration(hours: 1)),
        ],
      );
      harness.clock.advance(const Duration(seconds: 30));
      await walk(schedulers: [scheduler], span: const Duration(minutes: 5));
      expect(starts.length, inInclusiveRange(4, 5));
    });
  });

  group('fleet control', () {
    test(
      'skips the occurrences of a paused cron on every instance until resumed',
      () async {
        var runs = 0;
        final cron = everyMinute(name: 'pausable', work: () async => runs++);
        final first = await Scheduler.initialize(crons: [cron]);
        final second = await Scheduler.initialize(crons: [cron]);
        await first.pause(cron);
        expect((await second.states()).single.isPaused, isTrue);
        harness.clock.advance(const Duration(seconds: 30));
        second.tick();
        await second.settled();
        expect(runs, 0);
        expect(
          harness.messages,
          contains('occurrence skipped, paused'),
        );
        await first.resume(cron);
        harness.clock.advance(const Duration(minutes: 1));
        second.tick();
        await second.settled();
        expect(runs, 1);
        expect((await first.states()).single.isPaused, isFalse);
      },
    );

    test(
      'reads the pause of an occurrence on the instance that won it only',
      () async {
        final cron = everyMinute(name: 'paused-fleet', work: () async {});
        final first = await Scheduler.initialize(crons: [cron]);
        final second = await Scheduler.initialize(crons: [cron]);
        await first.pause(cron);
        harness.clock.advance(const Duration(seconds: 30));
        first.tick();
        second.tick();
        await Future.wait([first.settled(), second.settled()]);
        expect(
          harness.messages.where((m) => m == 'occurrence skipped, paused'),
          hasLength(1),
          reason: 'every instance read the pause before the lock',
        );
      },
    );

    test('skips the retry of a cron paused after its failure', () async {
      final attempts = <int>[];
      final halted = CronClientBuilder('halted')
        ..schedule(Schedule.every(const Duration(hours: 1)))
        ..run((
          run,
        ) async {
          attempts.add(run.attempt);
          throw StateError('broken');
        })
        ..retry(2);
      final scheduler = await Scheduler.initialize(crons: [halted]);
      harness.clock.advance(const Duration(minutes: 59, seconds: 30));
      scheduler.tick();
      await scheduler.settled();
      await scheduler.pause(halted);
      harness.clock.advance(CronRetry.firstDelay);
      scheduler.tick();
      await scheduler.settled();
      expect(attempts, [1]);
    });

    test(
      'runs a triggered cron now, paused or not, with now as its occurrence',
      () async {
        CronRun? seen;
        final onDemand = CronClientBuilder('on-demand')
          ..schedule(
            Schedule.monthly(day: const MonthDay.on(1), at: TimeOfDay.midnight),
          )
          ..run((run) async => seen = run);
        final scheduler = await Scheduler.initialize(crons: [onDemand]);
        await scheduler.pause(onDemand);
        expect(await scheduler.trigger(onDemand), isTrue);
        expect(seen?.occurrence, DateTime.utc(2026, 10, 1, 9, 0, 30));
        expect(
          (await scheduler.states()).single.lastStatus,
          CronStatus.succeeded,
        );
      },
    );

    test(
      'does not trigger a cron whose previous occurrence still runs elsewhere',
      () async {
        final started = Completer<void>();
        final release = Completer<void>();
        final cron = everyMinute(
          name: 'exclusive',
          work: () async {
            if (!started.isCompleted) started.complete();
            await release.future;
          },
        );
        final busy = await Scheduler.initialize(crons: [cron]);
        final idle = await Scheduler.initialize(crons: [cron]);
        harness.clock.advance(const Duration(seconds: 30));
        busy.tick();
        await started.future;
        expect(await idle.trigger(cron), isFalse);
        release.complete();
        await busy.settled();
      },
    );

    test('refuses a cron it was not given', () async {
      final scheduler = await Scheduler.initialize(
        crons: [everyMinute(name: 'known', work: () async {})],
      );
      final stray = everyMinute(name: 'stray', work: () async {});
      expect(() => scheduler.pause(stray), throwsArgumentError);
      expect(() => scheduler.resume(stray), throwsArgumentError);
      expect(() => scheduler.trigger(stray), throwsArgumentError);
    });

    test('finds a cron by its name, or nothing', () async {
      final known = everyMinute(name: 'known', work: () async {});
      final scheduler = await Scheduler.initialize(crons: [known]);
      expect(scheduler.key('known').get(), same(known));
      expect(scheduler.key('unknown').get(), isNull);
    });
  });

  test(
    'refuses a concurrency under one, which would run no cron',
    () => expectLater(
      () => Scheduler.initialize(crons: [], concurrency: 0),
      throwsA(
        isA<ArgumentError>().having((e) => e.name, 'name', 'concurrency'),
      ),
    ),
  );

  test(
    'refuses two crons under one name',
    () => expectLater(
      () => Scheduler.initialize(
        crons: [
          everyMinute(name: 'twin', work: () async {}),
          everyMinute(name: 'twin', work: () async {}),
        ],
      ),
      throwsA(isA<DuplicateDeclarationError>()),
    ),
  );
}
