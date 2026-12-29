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
import 'package:fiber_backend_services/src/cron/state/cache_state_store.dart';
import 'package:fiber_backend_services/src/cron/state/state_store.dart';
import 'package:fiber_backend_services/testing.dart';

import '../../support/clients.dart';
import '../support/cron_harness.dart';

const System _system = System.trusted('postgres state store test');

void main() {
  final harness = useCronHarness();

  setUpAll(() async {
    await TestDatabase.initialize();
    Migrations.registerOwn('cron');
    await Postgres.migrate();
  });
  tearDownAll(() async {
    await TestDatabase.dispose();
    Migrations.reset();
  });
  setUp(() => Postgres.unscopedSql(_system, 'DELETE FROM __cron_state__'));
  tearDown(() => StateStore.current = const CacheStateStore());

  void forgetTheCache() => CacheStore.use(MemoryCacheStore());

  test('keeps a pause across a restart on an empty cache', () async {
    final nightly = everyMinute(name: 'nightly', work: () async {});
    await CronCapability.initialize(crons: [nightly], isDurable: true);
    await CronCapability.pause(nightly);
    forgetTheCache();
    await CronCapability.initialize(crons: [nightly], isDurable: true);
    expect((await CronCapability.states()).single.isPaused, isTrue);
    await CronCapability.resume(nightly);
    expect((await CronCapability.states()).single.isPaused, isFalse);
  });

  test('skips the occurrences of a cron paused before the restart', () async {
    var runs = 0;
    final paused = everyMinute(name: 'held', work: () async => runs++);
    await CronCapability.initialize(crons: [paused], isDurable: true);
    await CronCapability.pause(paused);
    forgetTheCache();
    final scheduler = await Scheduler.initialize(
      crons: [everyMinute(name: 'held', work: () async => runs++)],
    );
    harness.clock.advance(const Duration(seconds: 30));
    scheduler.tick();
    await scheduler.settled();
    expect(runs, 0);
    expect(harness.messages, contains('occurrence skipped, paused'));
  });

  test('keeps the last success when a later try fails', () async {
    var isFailing = false;
    final cron = everyMinute(
      name: 'flaky',
      work: () async {
        if (isFailing) throw StateError('down');
      },
    );
    await CronCapability.initialize(crons: [cron], isDurable: true);
    final scheduler = await Scheduler.initialize(crons: [cron]);
    harness.clock.advance(const Duration(seconds: 30));
    scheduler.tick();
    await scheduler.settled();
    isFailing = true;
    harness.clock.advance(const Duration(minutes: 1));
    scheduler.tick();
    await scheduler.settled();
    forgetTheCache();
    final state = (await scheduler.states()).single;
    expect(state.lastStatus, CronStatus.failed);
    expect(state.lastError, 'StateError');
    expect(state.lastOccurrence, DateTime.utc(2026, 10, 1, 9, 2));
    expect(state.lastSucceededAt, DateTime.utc(2026, 10, 1, 9, 1));
  });

  test(
    'reads the crons in the order asked, those never seen as fresh',
    () async {
      final seen = everyMinute(name: 'seen', work: () async {});
      final fresh = everyMinute(name: 'fresh', work: () async {});
      await CronCapability.initialize(crons: [fresh, seen], isDurable: true);
      await CronCapability.pause(seen);
      final states = await CronCapability.states();
      expect(states.map((state) => state.name).toList(), ['fresh', 'seen']);
      expect(states.map((state) => state.isPaused).toList(), [false, true]);
      expect(states.first.lastStatus, isNull);
    },
  );
}
