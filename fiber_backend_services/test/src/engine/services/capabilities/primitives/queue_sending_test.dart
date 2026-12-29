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

import 'package:fiber_backend_services/src/engine/kit.dart' show envelopeBody, ownTablesOf;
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

final class _Refused implements Exception {
  final String what;

  const _Refused(this.what);

  @override
  String toString() => '_Refused: $what';
}

final class _Host implements QueueSendingHost {
  final PostgresPoolHandle? pool;
  final List<String> steps = [];
  final List<QueueSendingLine> lines = [];
  final Set<String> refused = {};
  final List<List<String>> claims = [];
  Error? removeFailure;

  _Host([this.pool]);

  @override
  PostgresReactionSession session() => switch (pool) {
    final pool? => PostgresReactionSession(pool: pool),
    null => throw StateError('no database is open'),
  };

  @override
  Future<void> publish({required String queue, required String body}) async {
    steps.add('publish $queue $body');
    if (refused.contains(queue)) throw _Refused(queue);
  }

  @override
  Future<bool> lock({required String key, required String token, required Duration hold}) async {
    steps.add('lock $key $token ${hold.inMilliseconds}');
    return true;
  }

  @override
  Future<void> unlock({required String key, required String token}) async => steps.add('unlock $key $token');

  @override
  Future<List<String>> claim({required int turn, required Duration lease}) async {
    steps.add('claim $turn ${lease.inMilliseconds}');
    return claims.isEmpty ? const [] : claims.removeAt(0);
  }

  @override
  Future<void> remove({required List<String> members, required List<String> ids}) async {
    steps.add('remove ${members.length} $ids');
    if (removeFailure case final failure?) throw failure;
  }

  @override
  Future<void> park({required String queue, required String body, required String id, required Duration delay}) async =>
      steps.add('park $queue $id ${delay.inMilliseconds}');

  @override
  Future<void> debounce({
    required String queue,
    required String key,
    required String body,
    required String id,
    required Duration quiet,
    required Duration lease,
  }) async => steps.add('debounce $queue $key $id ${quiet.inMilliseconds} ${lease.inMilliseconds}');

  @override
  void log(QueueSendingLine line) => lines.add(line);
}

String _member({required String queue, required String id}) =>
    '{"queue":"$queue","body":${_quoted(envelopeBody(id: id, attempt: 1, data: '{"n":1}'))}}';

String _quoted(String text) => '"${text.replaceAll(r'\', r'\\').replaceAll('"', r'\"')}"';

Future<QueueSendingHandle> _sending({required _Host host, required bool isDurable}) async {
  final sending = await QueueSendingHandle.initialize(
    host: host,
    isDurable: isDurable,
    prefix: 'p1',
    turnTimeout: const Duration(seconds: 30),
  );
  addTearDown(sending.dispose);
  return sending;
}

void main() {
  group('in Valkey', () {
    test('publishes the due members and removes them with the unreadable ones', () async {
      // Arrange
      final host = _Host()
        ..claims.add([_member(queue: 'mail', id: 'j1'), 'not json', _member(queue: 'mail', id: 'j2')]);
      final sending = await _sending(host: host, isDurable: false);

      // Act
      final promoted = await sending.promote();

      // Assert
      expect(promoted, 2);
      expect(host.steps.first, 'claim 100 30000');
      expect(host.steps.last, 'remove 3 [, j1, j2]');
      expect(host.lines.map((line) => line.message).toList(), ['removed unreadable delayed jobs']);
      expect(host.lines.single.fields, {'count': 1});
    });

    test('throws the error of the host itself when the removal fails', () async {
      // Arrange
      final failure = StateError('valkey broke');
      final host = _Host()
        ..claims.add([_member(queue: 'mail', id: 'j1')])
        ..removeFailure = failure;
      final sending = await _sending(host: host, isDurable: false);

      // Act
      final thrown = await sending.promote().then<Object?>((_) => null, onError: (Object error) => error);

      // Assert
      expect(thrown, same(failure));
    });

    test('logs the first failure of its loop with the error of the host, then its recovery', () async {
      // Arrange
      final failure = StateError('valkey broke');
      final host = _Host()
        ..claims.add([_member(queue: 'mail', id: 'j1')])
        ..removeFailure = failure;
      final sending = await _sending(host: host, isDurable: false)
        ..start(isOutbox: false);

      // Act
      await Future<void>.delayed(const Duration(milliseconds: 100));
      host.removeFailure = null;
      await Future<void>.delayed(const Duration(milliseconds: 900));
      await sending.stop(isOutbox: false);

      // Assert
      expect(
        host.lines.map((line) => line.message).toList(),
        ['delayed jobs not promoted', 'delayed jobs promoted again'],
      );
      expect(host.lines.first.level, QueueSendingLevel.failure);
      expect(host.lines.first.error, same(failure));
      expect(host.lines.last.level, QueueSendingLevel.info);
    });
  });

  test('throws what the host threw for its session', () async {
    // Arrange
    final sending = await _sending(host: _Host(), isDurable: true);

    // Act
    final thrown = await sending.relay().then<Object?>((_) => null, onError: (Object error) => error);

    // Assert
    expect(thrown, isA<StateError>().having((error) => error.message, 'message', 'no database is open'));
  });

  group('in Postgres', () {
    late String schema;
    late PostgresPoolHandle admin;
    late PostgresPoolHandle pool;

    setUp(() async {
      schema = 'engine_qs_${DateTime.now().microsecondsSinceEpoch}';
      admin = await _pool();
      await admin.execute('CREATE SCHEMA $schema');
      pool = await _pool(schema: schema);
      await pool.execute(ownTablesOf('queue'), isSimple: true);
    });

    tearDown(() async {
      pool.dispose();
      await admin.execute('DROP SCHEMA $schema CASCADE');
      admin.dispose();
    });

    Future<List<String>> rows(String sql) async =>
        (await pool.execute(sql)).map((row) => row.map((value) => '$value').toList().join(' ')).toList();

    test('relays the committed jobs, parks a delayed one and holds back a refused one', () async {
      // Arrange
      final host = _Host(pool)..refused.add('refused');
      final sending = await _sending(host: host, isDurable: true);
      final now = envelopeBody(id: 'j1', attempt: 1, data: '{}');
      final later = envelopeBody(id: 'j2', attempt: 1, data: '{}');
      final refused = envelopeBody(id: 'j3', attempt: 1, data: '{}');
      await pool.execute(
        'INSERT INTO __queue_outbox__ (queue, body, due_at) VALUES '
        r"('mail', $1, now()), ('mail', $2, now() + interval '1 hour'), ('refused', $3, now())",
        parameters: [now, later, refused],
      );

      // Act
      final relayed = await sending.relay();

      // Assert
      expect(relayed, 2);
      expect(host.steps, unorderedEquals(['publish mail $now', 'publish refused $refused']));
      expect(await rows('SELECT queue, failures FROM __queue_outbox__'), ['refused 1']);
      expect(await rows('SELECT queue, job_id FROM __queue_delayed__'), ['mail j2']);
      expect(host.lines.single.message, 'queue outbox jobs not sent, tried again later');
      expect(host.lines.single.fields, {'count': 1, 'reason': '_Refused: refused'});
    });

    test('publishes the due delayed jobs and counts a failure on a refused one', () async {
      // Arrange
      final host = _Host(pool)..refused.add('refused');
      final sending = await _sending(host: host, isDurable: true);
      await pool.execute(
        'INSERT INTO __queue_delayed__ (queue, job_id, body, due_at) VALUES '
        "('mail', 'j1', 'b1', now()), ('refused', 'j2', 'b2', now()), ('mail', 'j3', 'b3', now() + interval '1 hour')",
      );

      // Act
      final promoted = await sending.promote();

      // Assert
      expect(promoted, 1);
      expect(await rows('SELECT job_id, failures FROM __queue_delayed__ ORDER BY job_id'), ['j2 1', 'j3 0']);
      expect(host.lines.single.fields, {'count': 1, 'reason': 'refused: _Refused: refused'});
    });
  });
}
