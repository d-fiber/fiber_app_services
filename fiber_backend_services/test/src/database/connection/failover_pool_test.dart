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

import 'package:fiber_backend_services/src/database/connection/database_session.dart';
import 'package:fiber_backend_services/src/database/connection/database_url.dart';
import 'package:fiber_backend_services/src/engine/services.dart';
import 'package:test/test.dart';

import '../support/postgres_relay.dart';

const String _refusingHost = '127.0.0.1:1';

Uri _testUrl() {
  final raw = Platform.environment['DATABASE_TEST_URL'];
  if (raw == null || raw.isEmpty) fail('DATABASE_TEST_URL is not set');
  return Uri.parse(raw);
}

String _server() {
  final url = _testUrl();
  return '${url.host}:${url.port}';
}

Future<DatabasePool> _pool({required List<String> hosts, String target = 'any'}) async {
  final url = _testUrl();
  final address = DatabaseUrl.parse(
    raw:
        '${url.scheme}://${url.userInfo}@${hosts.join(',')}${url.path}'
        '?${url.query}&target_session_attrs=$target&connect_timeout_ms=2000',
  );
  return DatabasePool(await address.createPool());
}

Future<String> _readOnlySetting(DatabasePool pool) async =>
    (await pool.execute(sql: 'SHOW transaction_read_only')).single[0]! as String;

void main() {
  late PostgresRelay standby;
  final pools = <DatabasePool>[];

  Future<DatabasePool> initializePool({required List<String> hosts, String target = 'any'}) async {
    final pool = await _pool(hosts: hosts, target: target);
    pools.add(pool);
    return pool;
  }

  setUp(() async {
    final url = _testUrl();
    standby = await PostgresRelay.start(host: url.host, port: url.port, isReadOnly: true);
  });

  tearDown(() async {
    for (final pool in pools) {
      pool.dispose();
    }
    pools.clear();
    await standby.dispose();
  });

  test('opens on the next host when the first refuses connections', () async {
    final pool = await initializePool(hosts: [_refusingHost, _server()]);
    expect(await _readOnlySetting(pool), 'off');
    expect(await _readOnlySetting(pool), 'off');
  });

  test('the relay plays a host whose sessions refuse writes', () async {
    final pool = await initializePool(hosts: ['127.0.0.1:${standby.port}', _server()]);
    expect(await _readOnlySetting(pool), 'on');
  });

  test('passes a host that refuses writes when read-write is asked', () async {
    final pool = await initializePool(
      hosts: [
        '127.0.0.1:${standby.port}',
        _server(),
      ],
      target: 'read-write',
    );
    expect(await _readOnlySetting(pool), 'off');
    await pool.execute(sql: 'CREATE TEMPORARY TABLE failover_probe (n int)');
  });

  test(
    'goes to the host that refuses writes when read-only is asked',
    () async {
      final pool = await initializePool(
        hosts: [
          _server(),
          '127.0.0.1:${standby.port}',
        ],
        target: 'read-only',
      );
      expect(await _readOnlySetting(pool), 'on');
    },
  );

  test('refuses to open when no host is the kind of server asked', () async {
    final pool = await initializePool(hosts: [_server()], target: 'standby');
    await expectLater(
      pool.execute(sql: 'SELECT 1'),
      throwsA(
        isA<PostgresUnavailable>().having(
          (error) => error.message,
          'message',
          contains('standby'),
        ),
      ),
    );
  });

  test('takes a primary when prefer-standby finds no standby', () async {
    final pool = await initializePool(hosts: [_refusingHost, _server()], target: 'prefer-standby');
    expect(await _readOnlySetting(pool), 'off');
  });

  test('runs a failed statement on no other connection', () async {
    final pool = await initializePool(hosts: [_server(), _server()]);
    final lease = await pool.lease();
    addTearDown(lease.release);
    await lease.execute(sql: 'CREATE TEMPORARY SEQUENCE failover_runs');
    await expectLater(
      lease.execute(sql: "SELECT nextval('failover_runs') / 0"),
      throwsA(isA<PostgresServerError>()),
    );
    final runs = await lease.execute(sql: "SELECT currval('failover_runs')");
    expect(
      runs.single[0],
      1,
      reason: 'a statement that ran is never sent again',
    );
  });

  test('throws the error of the last host when none answers', () async {
    final pool = await initializePool(hosts: [_refusingHost, '127.0.0.1:2']);
    await expectLater(
      pool.execute(sql: 'SELECT 1'),
      throwsA(isA<PostgresUnavailable>()),
    );
  });
}
