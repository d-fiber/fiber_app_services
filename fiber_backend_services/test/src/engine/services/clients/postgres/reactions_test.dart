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
import 'dart:io';

import 'package:fiber_backend_services/src/engine/kit.dart' show ownTablesOf;
import 'package:fiber_backend_services/src/engine/services.dart';
import 'package:test/test.dart';

Future<PostgresPoolHandle> _pool({String? schema}) {
  final raw = Platform.environment['DATABASE_TEST_URL'];
  if (raw == null) fail('DATABASE_TEST_URL is not set');
  final url = Uri.parse(raw);
  final credentials = url.userInfo.split(':');
  return PostgresPoolHandle.initialize(
    endpoints: [PostgresEndpoint(host: url.host, port: url.port)],
    database: url.path.substring(1),
    user: Uri.decodeComponent(credentials.first),
    password: credentials.length > 1 ? Uri.decodeComponent(credentials[1]) : null,
    encryption: PostgresEncryption.disable,
    maxConnections: 4,
    connectTimeout: const Duration(seconds: 5),
    onOpen: schema == null ? null : 'SET search_path TO $schema',
  );
}

const Set<PostgresRowOperation> _all = {
  PostgresRowOperation.insert,
  PostgresRowOperation.update,
  PostgresRowOperation.delete,
};

void main() {
  late String schema;
  late PostgresPoolHandle admin;
  late PostgresPoolHandle pool;
  late PostgresReactionSession session;
  late List<PostgresChange> changes;
  late StateError? failure;
  late List<PostgresReactionEvent> events;
  late PostgresReactions reactions;

  setUp(() async {
    schema = 'engine_rx_${DateTime.now().microsecondsSinceEpoch}';
    admin = await _pool();
    await admin.execute('CREATE SCHEMA $schema');
    pool = await _pool(schema: schema);
    await pool.execute(ownTablesOf('trigger'), isSimple: true);
    await pool.execute('CREATE TABLE orders (id int PRIMARY KEY, total numeric)');
    await pool.execute('CREATE TABLE notes (id int PRIMARY KEY)');
    session = PostgresReactionSession(pool: pool);
    changes = [];
    failure = null;
    events = [];
    reactions = await PostgresReactions.initialize(
      onChange: (change) {
        changes.add(change);
        if (failure case final StateError error) throw error;
      },
      stillFollowed: (tables) => tables.map((_) => true).toList(),
    );
  });

  tearDown(() async {
    reactions.dispose();
    pool.dispose();
    await admin.execute('DROP SCHEMA $schema CASCADE');
    admin.dispose();
  });

  Future<PostgresInstalled> install() => reactions.install(
    session: session,
    declared: [
      const PostgresReactionTable(
        table: 'orders',
        operations: {PostgresRowOperation.insert},
        reacted: {PostgresRowOperation.insert},
        textColumns: ['total'],
      ),
      const PostgresReactionTable(table: 'notes', operations: _all, reacted: {}),
    ],
    onEvent: events.add,
  );

  test('installs the captures and hands each change to its reaction', () async {
    // Arrange
    final installed = await install();
    await pool.execute('INSERT INTO orders VALUES (1, 12.50)');

    // Act
    final claimed = await reactions.deliver(session: session, onEvent: events.add);

    // Assert
    expect(installed.wakers, {'orders', 'notes'});
    expect(installed.followable, {'notes'});
    expect(claimed, 1);
    expect(changes.single.table, 'orders');
    expect(changes.single.operation, PostgresRowOperation.insert);
    expect(changes.single.before, isNull);
    expect(changes.single.after, {'id': 1, 'total': '12.50'});
    expect(changes.single.at.isUtc, isTrue);
    expect((await PostgresReactions.backlog(session: session)).waiting, 0);
    expect(
      events.whereType<PostgresReactionLine>().map((line) => line.message),
      contains('installed'),
    );
  });

  test('keeps a change whose reaction failed for another attempt later', () async {
    // Arrange
    await install();
    await pool.execute('INSERT INTO orders VALUES (2, 1)');
    failure = StateError('the receipt broke');

    // Act
    final claimed = await reactions.deliver(session: session, onEvent: events.add);

    // Assert
    expect(claimed, 1);
    final line = events.whereType<PostgresReactionLine>().last;
    expect(line.level, PostgresReactionLevel.warning);
    expect(line.message, 'reaction failed, tried again later');
    expect(line.fields, {
      'change': changes.single.id,
      'table': 'orders',
      'operation': 'INSERT',
      'attempt': 1,
      'reason': 'Bad state: the receipt broke',
    });
    final backlog = await PostgresReactions.backlog(session: session);
    expect(backlog.waiting, 1);
    expect(backlog.failed, 0);
    expect(await reactions.deliver(session: session), 0);
  });

  test('throws a StateError naming a table that does not exist', () async {
    // Act
    final installing = reactions.install(
      session: session,
      declared: [
        const PostgresReactionTable(table: 'missing', operations: _all, reacted: _all),
      ],
    );

    // Assert
    await expectLater(
      installing,
      throwsA(isA<StateError>().having((error) => error.message, 'message', contains('missing'))),
    );
  });

  test('follows a table only the realtime watches, once per instance', () async {
    // Arrange
    await install();

    // Act
    final first = await reactions.follow(session: session, table: 'notes');
    final second = await reactions.follow(session: session, table: 'notes');
    final reacted = await reactions.follow(session: session, table: 'orders');

    // Assert
    expect(first.isFollowed, isFalse);
    expect(first.isStarted, isTrue);
    expect(second.isFollowed, isTrue);
    expect(second.isStarted, isFalse);
    expect(reacted.isFollowed, isTrue);
    expect(reacted.isStarted, isFalse);
  });

  test('runs the delivery until it stops, a wake taking a turn at once', () async {
    // Arrange
    await install();
    final running = reactions.run(session: session);
    await pool.execute('INSERT INTO orders VALUES (3, 1)');

    // Act
    reactions.wake();
    for (var tries = 0; changes.isEmpty && tries < 100; tries++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    reactions.stop();

    // Assert
    await running.timeout(const Duration(seconds: 5));
    expect(changes.single.id, isPositive);
  });

  test('gives the failed changes their attempts again', () async {
    // Arrange
    await install();
    await pool.execute('INSERT INTO orders VALUES (4, 1)');
    await pool.execute('UPDATE __trigger_outbox__ SET failed_at = now()');

    // Act
    final retried = await PostgresReactions.retryFailed(session: session, onEvent: events.add);

    // Assert
    expect(retried, 1);
    expect(events.whereType<PostgresReactionLine>().last.message, 'failed changes tried again');
    expect((await PostgresReactions.backlog(session: session)).failed, 0);
  });
}
