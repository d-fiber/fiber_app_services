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

import 'package:fiber_backend_services/src/engine/kit.dart' show CronSchedule;
import 'package:fiber_backend_services/src/engine/services.dart';
import 'package:test/test.dart';

final DateTime _nine = DateTime.utc(2026, 10, 1, 9);

final class _Host implements CronHost {
  DateTime clock;
  final Map<String, String> locks = {};
  final List<String> heard = [];
  final List<String> messages = [];
  final List<int> works = [];
  final Set<String> refused = {};
  Error? failure;

  _Host(this.clock);

  @override
  DateTime now() => clock;

  @override
  Future<bool> claim({required String key, required String token, required Duration hold}) async {
    if (refused.contains(key)) throw StateError('store down');
    if (locks.containsKey(key)) return false;
    locks[key] = token;
    return true;
  }

  @override
  Future<bool> extend({required String key, required String token, required Duration hold}) async =>
      locks[key] == token;

  @override
  Future<void> release({required String key, required String token}) async {
    if (locks[key] == token) locks.remove(key);
  }

  @override
  Future<bool> isPaused(int cron) async => false;

  @override
  Future<void> hear(CronHeard news) async {
    heard.add('${news.kind.name} ${news.cron} ${news.attempt} ${news.end?.name ?? news.skip ?? ''}');
    if (news.error case final error?) heard.add('error $error');
  }

  @override
  Future<void> work({required int run, required int cron, required DateTime occurrence, required int attempt}) async {
    works.add(cron);
    if (failure case final failure?) throw failure;
  }

  @override
  void cancel(int run) {}

  @override
  void log(CronLine line) => messages.add(line.message);
}

Future<CronHandle> _initialize({required _Host host, required List<CronDeclared> crons}) =>
    CronHandle.initialize(host, concurrency: 20, now: host.clock, crons: crons);

CronDeclared _everyMinute({required String name, int retries = 0}) => CronDeclared(
  name: name,
  schedule: CronSchedule.every(const Duration(minutes: 1)).handle,
  timeout: const Duration(minutes: 1),
  retries: retries,
);

void main() {
  test('refuses a name given twice, at the place of the second', () async {
    final host = _Host(_nine);

    final initialized = CronHandle.initialize(
      host,
      concurrency: 20,
      now: _nine,
      crons: [
        _everyMinute(name: 'a'),
        _everyMinute(name: 'b'),
        _everyMinute(name: 'a'),
      ],
    );

    await expectLater(
      initialized,
      throwsA(
        isA<CronRefused>()
            .having((refused) => refused.reason, 'reason', CronRefusal.duplicate)
            .having((refused) => refused.cron, 'cron', 2),
      ),
    );
  });

  test('refuses a cron with no schedule and fewer than one place', () async {
    final host = _Host(_nine);
    const unscheduled = CronDeclared(name: 'none', schedule: null, timeout: Duration(minutes: 1));

    final none = CronHandle.initialize(host, concurrency: 20, now: _nine, crons: const [unscheduled]);
    final closed = CronHandle.initialize(
      host,
      concurrency: 0,
      now: _nine,
      crons: [_everyMinute(name: 'a')],
    );

    await expectLater(
      none,
      throwsA(isA<CronRefused>().having((refused) => refused.reason, 'reason', CronRefusal.unscheduled)),
    );
    await expectLater(
      closed,
      throwsA(isA<CronRefused>().having((refused) => refused.reason, 'reason', CronRefusal.concurrency)),
    );
  });

  test('runs a due occurrence once, tells its observers and gives its lock back', () async {
    final host = _Host(_nine.add(const Duration(seconds: 30)));
    final handle = await _initialize(
      host: host,
      crons: [_everyMinute(name: 'cleanup')],
    );
    addTearDown(handle.dispose);

    final started = handle.tick(_nine.add(const Duration(minutes: 1)));
    await handle.settled();

    expect(started, 1);
    expect(host.works, [0]);
    expect(host.heard, ['started 0 1 ', 'ended 0 1 succeeded']);
    expect(host.locks.keys.where((key) => key.startsWith('cron:running:')), isEmpty);
  });

  test('keeps the error of the work, which its observers hear, and plans a retry', () async {
    final host = _Host(_nine.add(const Duration(seconds: 30)))..failure = StateError('flaky');
    final handle = await _initialize(
      host: host,
      crons: [_everyMinute(name: 'flaky', retries: 2)],
    );
    addTearDown(handle.dispose);

    handle.tick(_nine.add(const Duration(minutes: 1)));
    await handle.settled();

    expect(host.heard.first, 'started 0 1 ');
    expect(host.heard[1], 'retried 0 1 failed');
    expect(host.heard[2], 'error Bad state: flaky');
  });

  test('skips an occurrence whose lock the store refused, with the error of the store', () async {
    final host = _Host(_nine.add(const Duration(seconds: 30)));
    final handle = await _initialize(
      host: host,
      crons: [_everyMinute(name: 'down')],
    );
    addTearDown(handle.dispose);
    host.refused.add('cron:lock:down:${_nine.add(const Duration(minutes: 1)).millisecondsSinceEpoch}');

    handle.tick(_nine.add(const Duration(minutes: 1)));
    await handle.settled();

    expect(host.works, isEmpty);
    expect(host.heard, ['skipped 0 1 3', 'error Bad state: store down']);
  });

  test('triggers a cron now and answers whether its work ran', () async {
    final host = _Host(_nine);
    final handle = await _initialize(
      host: host,
      crons: [_everyMinute(name: 'manual')],
    );
    addTearDown(handle.dispose);

    final isRun = await handle.trigger(cron: 0, now: _nine);

    expect(isRun, isTrue);
    expect(host.messages, contains('occurrence triggered'));
  });

  test('gives the next occurrence planned for each cron, until a tick, and whether it is overdue', () async {
    final host = _Host(_nine);
    final handle = await _initialize(
      host: host,
      crons: [
        _everyMinute(name: 'a'),
        _everyMinute(name: 'b'),
      ],
    );
    addTearDown(handle.dispose);

    final views = handle.view(_nine.add(const Duration(minutes: 5)), [
      CronStored(isPaused: false, last: _nine),
      CronStored(isPaused: true, last: _nine),
    ]);

    expect(views.map((view) => view.next), everyElement(_nine.add(const Duration(minutes: 1))));
    expect(views.map((view) => view.isOverdue), [true, false]);
  });

  test('stops its loop and lets go of it', () async {
    final host = _Host(_nine);
    final handle = (await _initialize(
      host: host,
      crons: [_everyMinute(name: 'loop')],
    ))..start();

    await handle.stop(const Duration(seconds: 1));
    handle.dispose();

    expect(host.works, isEmpty);
  });
}
