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

import 'package:fiber_backend_services/src/engine/services.dart';
import 'package:test/test.dart';

Future<PostgresPoolHandle> _pool() {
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
    maxConnections: 2,
    connectTimeout: const Duration(seconds: 5),
  );
}

const PostgresSetting _alice = PostgresSetting(name: 'fiber.owner', value: 'alice');

const PostgresSetting _quoted = PostgresSetting(name: 'fiber.owner', value: "o'neil");

const String _owner = "SELECT current_setting('fiber.owner', true) AS owner";

void main() {
  late PostgresPoolHandle pool;
  late String table;

  setUp(() async {
    pool = await _pool();
    table = 'engine_tx_${DateTime.now().microsecondsSinceEpoch}';
    await pool.execute('CREATE TABLE $table (id int PRIMARY KEY)');
  });

  tearDown(() async {
    await pool.execute('DROP TABLE $table');
    pool.dispose();
  });

  Future<List<Object?>> ids() async =>
      (await pool.execute('SELECT id FROM $table ORDER BY id')).map((row) => row.single).toList();

  test('commits what its body wrote, under the settings each statement reads', () async {
    // Arrange
    final transaction = await PostgresTransaction.begin(pool: pool, settings: [_alice]);

    // Act
    await transaction.execute(PostgresTransaction.root, 'INSERT INTO $table VALUES (1)');
    final start = await transaction.execute(PostgresTransaction.root, _owner);
    final quoted = await transaction.execute(PostgresTransaction.root, _owner, settings: [_quoted]);
    await transaction.end(isCommitted: true);

    // Assert
    expect(start.single.toColumnMap(), {'owner': 'alice'});
    expect(quoted.single.toColumnMap(), {'owner': "o'neil"});
    expect(await ids(), [1]);
  });

  test('rolls a refused guarded write back alone and commits the others', () async {
    // Arrange
    final transaction = await PostgresTransaction.begin(pool: pool);
    await transaction.execute(PostgresTransaction.root, 'INSERT INTO $table VALUES (1)');

    // Act
    final duplicate = transaction.execute(
      PostgresTransaction.root,
      'INSERT INTO $table VALUES (1)',
      isGuarded: true,
    );
    await expectLater(duplicate, throwsA(isA<PostgresServerError>().having((e) => e.code, 'code', '23505')));
    await transaction.execute(PostgresTransaction.root, 'INSERT INTO $table VALUES (2)');
    await transaction.end(isCommitted: true);

    // Assert
    expect(await ids(), [1, 2]);
  });

  test('rolls a nested frame back and answers the error that aborted it', () async {
    // Arrange
    final transaction = await PostgresTransaction.begin(pool: pool);
    await transaction.execute(PostgresTransaction.root, 'INSERT INTO $table VALUES (1)');
    final nested = await transaction.savepoint(PostgresTransaction.root);
    await transaction.execute(nested, 'INSERT INTO $table VALUES (2)');
    await expectLater(transaction.execute(nested, 'SELECT 1/0'), throwsA(isA<PostgresServerError>()));

    // Act
    final thrown = await transaction.release(frame: nested, isFailed: false);
    await transaction.execute(PostgresTransaction.root, 'INSERT INTO $table VALUES (3)');
    await transaction.end(isCommitted: true);

    // Assert
    expect(thrown, isA<PostgresServerError>().having((e) => e.code, 'code', '22012'));
    expect(await ids(), [1, 3]);
  });

  test('refuses a statement of an ended frame or beside a nested one', () async {
    // Arrange
    final transaction = await PostgresTransaction.begin(pool: pool);
    final nested = await transaction.savepoint(PostgresTransaction.root);

    // Act
    final beside = expectLater(transaction.execute(PostgresTransaction.root, 'SELECT 1'), throwsStateError);
    await transaction.release(frame: nested, isFailed: false);
    final late = expectLater(transaction.execute(nested, 'SELECT 1'), throwsStateError);

    // Assert
    await beside;
    await late;
    await transaction.end(isCommitted: true);
  });

  test('throws the error of a statement it could not write, and again at the end', () async {
    // Arrange
    final transaction = await PostgresTransaction.begin(pool: pool);
    await transaction.execute(PostgresTransaction.root, 'INSERT INTO $table VALUES (1)');

    // Act
    final unwritten = transaction.execute(PostgresTransaction.root, r'SELECT $1', parameters: [Object()]);

    // Assert
    await expectLater(unwritten, throwsArgumentError);
    await expectLater(transaction.end(isCommitted: true), throwsArgumentError);
    expect(await ids(), isEmpty);
  });

  test('keeps the settings of each statement started at once', () async {
    // Arrange
    final transaction = await PostgresTransaction.begin(pool: pool);

    // Act
    final answers = await Future.wait(
      ['a', 'b', 'a', "c'd"]
          .map(
            (owner) => transaction.execute(
              PostgresTransaction.root,
              _owner,
              settings: [PostgresSetting(name: 'fiber.owner', value: owner)],
            ),
          )
          .toList(),
    );
    await transaction.end(isCommitted: true);

    // Assert
    expect(answers.map((answer) => answer.single.single).toList(), ['a', 'b', 'a', "c'd"]);
  });

  test('runs a statement with its settings in one transaction, or answers null', () async {
    // Act
    final answer = await pool.once(sql: _owner, settings: [_alice]);
    final quoted = await pool.once(sql: _owner, settings: [_quoted]);
    final empty = await pool.once(sql: _owner, settings: const []);
    final outside = await pool.execute(_owner);

    // Assert
    expect(answer?.single.toColumnMap(), {'owner': 'alice'});
    expect(quoted, isNull);
    expect(empty, isNull);
    expect(outside.single.single, anyOf(isNull, ''));
  });
}
