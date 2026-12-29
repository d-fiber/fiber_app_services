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

import 'dart:io';
import 'dart:typed_data';

import 'package:fiber_backend_services/src/engine/services.dart';
import 'package:test/test.dart';

Future<PostgresPoolHandle> _pool({
  List<PostgresEndpoint>? endpoints,
  PostgresTarget target = PostgresTarget.any,
  Duration queryTimeout = const Duration(seconds: 30),
  int maxConnections = 2,
  String onOpen = "SET TIME ZONE 'UTC'",
}) async {
  final raw = Platform.environment['DATABASE_TEST_URL'];
  if (raw == null) fail('DATABASE_TEST_URL is not set');
  final url = Uri.parse(raw);
  final credentials = url.userInfo.split(':');
  return PostgresPoolHandle.initialize(
    endpoints: endpoints ?? [PostgresEndpoint(host: url.host, port: url.port)],
    database: url.path.substring(1),
    user: Uri.decodeComponent(credentials.first),
    password: credentials.length > 1 ? Uri.decodeComponent(credentials[1]) : null,
    encryption: PostgresEncryption.disable,
    maxConnections: maxConnections,
    connectTimeout: const Duration(seconds: 5),
    queryTimeout: queryTimeout,
    target: target,
    onOpen: onOpen,
  );
}

PostgresEndpoint _testHost() {
  final url = Uri.parse(Platform.environment['DATABASE_TEST_URL'] ?? '');
  return PostgresEndpoint(host: url.host, port: url.port);
}

void main() {
  test('migrates once, and refuses a list that changed or shrank', () async {
    final schema = 'engine_migrate_${DateTime.now().microsecondsSinceEpoch}';
    final admin = await _pool();
    addTearDown(admin.dispose);
    await admin.execute('CREATE SCHEMA $schema');
    addTearDown(() => admin.execute('DROP SCHEMA $schema CASCADE'));
    final pool = await _pool(onOpen: 'SET search_path TO $schema');
    addTearDown(pool.dispose);
    const create = PostgresMigration(
      name: 'create',
      sql: 'CREATE TABLE notes (id int)',
    );
    const index = PostgresMigration(
      name: 'index',
      sql: 'CREATE INDEX CONCURRENTLY notes_id ON notes (id)',
      isTransactional: false,
    );
    final heard = <String>[];
    void hear(PostgresMigrationEvent event) => heard.add(switch (event) {
      PostgresMigrationApplying(:final owner, :final version, :final name) => '$owner $version $name',
      PostgresIndexDropped(:final index) => 'dropped $index',
    });

    await pool.migrate(
      migrations: {
        'app': [create, index],
      },
      onEvent: hear,
    );
    await pool.migrate(
      migrations: {
        'app': [create, index],
      },
      onEvent: hear,
    );
    final changed = pool.migrate(
      migrations: {
        'app': [
          const PostgresMigration(name: 'create', sql: 'SELECT 1'),
          index,
        ],
      },
    );
    await expectLater(
      changed,
      throwsA(
        isA<PostgresMigrationChanged>()
            .having((change) => change.version, 'version', 1)
            .having((change) => change.applied, 'applied', 'create'),
      ),
    );
    final shrunk = pool.migrate(
      migrations: {
        'app': [create],
      },
    );

    await expectLater(
      shrunk,
      throwsA(
        isA<PostgresMigrationMissing>()
            .having((loss) => loss.version, 'version', 2)
            .having((loss) => loss.name, 'name', 'index'),
      ),
    );
    expect(heard, ['app 1 create', 'app 2 index']);
    final recorded = await admin.execute(
      'SELECT version, name FROM $schema.__migrations__ ORDER BY version',
    );
    expect(recorded.map((row) => row.toList()), [
      [1, 'create'],
      [2, 'index'],
    ]);
  });

  test('trusts only a certificate authority written in PEM', () {
    expect(isPostgresAuthority('not a certificate'), isFalse);
    expect(isPostgresAuthority(''), isFalse);
  });

  test('sends each kind of parameter and reads each kind of column', () async {
    final pool = await _pool();
    addTearDown(pool.dispose);
    final answer = await pool.execute(
      r'SELECT $1::bool AS b, $2::int8 AS i, $3::float8 AS d, $4::text AS t, '
      r'$5::bytea AS bytes, $6::jsonb AS j, $7::timestamptz AS at, '
      r'$8::text[] AS list, $9::numeric AS n, $10::uuid AS u, '
      r"$11::int4 AS nothing, DATE '2026-10-22' AS day, $12::int[] AS numbers",
      parameters: [
        true,
        -42,
        1.5,
        'a\'b"c',
        Uint8List.fromList([0, 255]),
        {
          'a': 1,
          'b': ['x'],
        },
        DateTime.utc(2026, 10, 22, 9, 30, 1, 2, 3),
        ['a', 'b"c', null],
        '12.340',
        '0192f0c4-1a2b-7c3d-8e4f-5a6b7c8d9e0f',
        null,
        [1, 2],
      ],
    );
    expect(answer.single.toColumnMap(), {
      'b': true,
      'i': -42,
      'd': 1.5,
      't': 'a\'b"c',
      'bytes': [0, 255],
      'j': {
        'a': 1,
        'b': ['x'],
      },
      'at': DateTime.utc(2026, 10, 22, 9, 30, 1, 2, 3),
      'list': ['a', 'b"c', null],
      'n': '12.340',
      'u': '0192f0c4-1a2b-7c3d-8e4f-5a6b7c8d9e0f',
      'nothing': null,
      'day': DateTime.utc(2026, 10, 22),
      'numbers': [1, 2],
    });
  });

  test('infers the type of a parameter from where it stands', () async {
    final pool = await _pool();
    addTearDown(pool.dispose);
    final answer = await pool.execute(
      r'SELECT $1 = ANY($2::text[]) AS found, $3 + 1 AS next',
      parameters: [
        'b',
        ['a', 'b'],
        41,
      ],
      types: [25],
    );
    expect(answer.single.toColumnMap(), {'found': true, 'next': 42});
  });

  test(
    'reads many rows of a type the connection has not met when described',
    () async {
      final pool = await _pool(
        maxConnections: 1,
        queryTimeout: const Duration(seconds: 3),
      );
      addTearDown(pool.dispose);
      await pool.execute('SELECT 1');
      final type = 'binding_mood_${DateTime.now().microsecondsSinceEpoch}';
      final lease = await pool.lease();
      await lease.execute(sql: 'BEGIN', isSimple: true);
      await lease.execute(
        sql: "CREATE TYPE $type AS ENUM ('calm', 'busy')",
        isSimple: true,
      );
      final rows = await lease.execute(
        sql: "SELECT 'busy'::$type AS mood, n FROM generate_series(1, \$1::int) AS n",
        parameters: [2000],
        isDescribed: true,
      );
      await lease.execute(sql: 'ROLLBACK', isSimple: true);
      await lease.release();
      expect(rows, hasLength(2000));
      expect(rows.last.toColumnMap(), {'mood': 'busy', 'n': 2000});
    },
  );

  test(
    'runs a statement between the statements sent with it, and leaves the '
    'transaction they open whatever fails',
    () async {
      final pool = await _pool(maxConnections: 1);
      addTearDown(pool.dispose);
      final lease = await pool.lease();
      addTearDown(lease.release);
      const begin = "BEGIN; SELECT set_config('fiber.probe', 'set', true)";
      final read = await lease.execute(
        sql: r"SELECT current_setting('fiber.probe', true) AS probe, $1::int AS n",
        parameters: [7],
        before: begin,
        after: 'COMMIT',
      );
      expect(read.single.toColumnMap(), {'probe': 'set', 'n': 7});
      await expectLater(
        lease.execute(
          sql: r'SELECT $1::int',
          parameters: ['not a number'],
          before: begin,
          after: 'COMMIT',
        ),
        throwsA(
          isA<PostgresServerError>().having((e) => e.code, 'code', '22P02'),
        ),
      );
      await expectLater(
        lease.execute(
          sql: 'SELECT 1',
          before: 'BEGIN; SELECT 1/0',
          after: 'COMMIT',
        ),
        throwsA(
          isA<PostgresServerError>().having((e) => e.code, 'code', '22012'),
        ),
        reason: 'the error of the statements before is the one thrown',
      );
      await expectLater(
        lease.execute(
          sql:
              'CREATE TEMP TABLE probe_deferred (n int UNIQUE '
              'DEFERRABLE INITIALLY DEFERRED)',
          isSimple: true,
        ),
        completes,
      );
      await expectLater(
        lease.execute(
          sql: 'INSERT INTO probe_deferred VALUES (1), (1)',
          before: 'BEGIN',
          after: 'COMMIT',
        ),
        throwsA(
          isA<PostgresServerError>().having((e) => e.code, 'code', '23505'),
        ),
        reason: 'the error of COMMIT is thrown when the statement succeeded',
      );
      final after = await lease.execute(
        sql: "SELECT current_setting('fiber.probe', true) AS probe",
      );
      expect(after.single.toColumnMap(), {'probe': ''});
      await expectLater(
        lease.execute(sql: 'SAVEPOINT probe', isSimple: true),
        throwsA(
          isA<PostgresServerError>().having((e) => e.code, 'code', '25P01'),
        ),
        reason: 'no transaction is left open on the connection',
      );
    },
  );

  test('counts the rows a statement changed', () async {
    final pool = await _pool();
    addTearDown(pool.dispose);
    final lease = await pool.lease();
    await lease.execute(sql: 'BEGIN', isSimple: true);
    await lease.execute(
      sql:
          'CREATE TEMP TABLE numbers (n int) ON COMMIT DROP; '
          'INSERT INTO numbers SELECT generate_series(1, 3)',
      isSimple: true,
    );
    final updated = await lease.execute(
      sql: r'UPDATE numbers SET n = n + 1 WHERE n > $1',
      parameters: [1],
    );
    await lease.execute(sql: 'ROLLBACK', isSimple: true);
    await lease.release();
    expect(updated.affectedRows, 2);
    expect(updated, isEmpty);
  });

  test(
    'throws the error of Postgres with its fields, and keeps the connection',
    () async {
      final pool = await _pool(maxConnections: 1);
      addTearDown(pool.dispose);
      final lease = await pool.lease();
      final pid = (await lease.execute(
        sql: 'SELECT pg_backend_pid() AS pid',
      )).single.single;
      await expectLater(
        lease.execute(sql: r'SELECT $1::int', parameters: ['not a number']),
        throwsA(
          isA<PostgresServerError>()
              .having((error) => error.code, 'code', '22P02')
              .having((error) => error.severity, 'severity', 'ERROR'),
        ),
      );
      await lease.release();
      final again = await pool.execute('SELECT pg_backend_pid() AS pid');
      expect(again.single.single, pid);
    },
  );

  test(
    'cancels a statement past its timeout, and closes its connection, so '
    'a late cancel stops no other statement',
    () async {
      final pool = await _pool(
        queryTimeout: const Duration(milliseconds: 300),
        maxConnections: 1,
      );
      addTearDown(pool.dispose);
      final lease = await pool.lease();
      final pid = (await lease.execute(
        sql: 'SELECT pg_backend_pid()',
      )).single.single;
      await expectLater(
        lease.execute(sql: 'SELECT pg_sleep(5)'),
        throwsA(
          isA<PostgresServerError>().having(
            (error) => error.code,
            'code',
            '57014',
          ),
        ),
      );
      await lease.release();
      final again = await pool.execute('SELECT pg_backend_pid()');
      expect(
        again.single.single,
        isNot(pid),
        reason: 'the next statement runs on another connection',
      );
      final unbounded = await pool.execute(
        'SELECT pg_sleep(0.5), 1 AS one',
        timeout: Duration.zero,
      );
      expect(unbounded.single.toColumnMap()['one'], 1);
    },
  );

  test(
    'closes every connection to a server that refuses writes, as after a '
    'failover',
    () async {
      final pool = await _pool();
      addTearDown(pool.dispose);
      Future<Object?> pidOf(PostgresLease lease) async =>
          (await lease.execute(sql: 'SELECT pg_backend_pid()')).single.single;
      final demoted = await pool.lease();
      final idle = await pool.lease();
      final before = {await pidOf(demoted), await pidOf(idle)};
      await idle.release();
      await demoted.execute(
        sql: 'SET default_transaction_read_only = on',
        isSimple: true,
      );
      await expectLater(
        demoted.execute(sql: 'CREATE TEMP TABLE written (n int)', isSimple: true),
        throwsA(
          isA<PostgresServerError>().having(
            (error) => error.code,
            'code',
            '25006',
          ),
        ),
      );
      await demoted.release();
      final first = await pool.lease();
      final second = await pool.lease();
      final after = {await pidOf(first), await pidOf(second)};
      await first.release();
      await second.release();
      expect(
        after.intersection(before),
        isEmpty,
        reason: 'no connection to the demoted server is lent again',
      );
    },
  );

  test('moves to the next host when the first does not answer', () async {
    final pool = await _pool(
      endpoints: [
        const PostgresEndpoint(host: '127.0.0.1', port: 1),
        _testHost(),
      ],
    );
    addTearDown(pool.dispose);
    final answer = await pool.execute('SELECT 1 AS one');
    expect(answer.single.toColumnMap(), {'one': 1});
  });

  test('refuses a host whose session is not of the kind asked for', () async {
    final pool = await _pool(target: PostgresTarget.standby);
    addTearDown(pool.dispose);
    await expectLater(
      pool.execute('SELECT 1'),
      throwsA(
        isA<PostgresUnavailable>().having(
          (failure) => failure.message,
          'message',
          contains('standby'),
        ),
      ),
    );
    final preferred = await _pool(target: PostgresTarget.preferStandby);
    addTearDown(preferred.dispose);
    expect((await preferred.execute('SELECT 1 AS one')).single.toColumnMap(), {
      'one': 1,
    });
  });

  test('refuses statements once closed', () async {
    final pool = await _pool()
      ..dispose();
    await expectLater(pool.execute('SELECT 1'), throwsA(isA<StateError>()));
  });
}
