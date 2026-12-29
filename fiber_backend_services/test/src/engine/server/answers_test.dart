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
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fiber_backend_services/src/engine/engine.dart';
import 'package:test/test.dart';

import '../support/http.dart';

void main() {
  late EngineServer server;

  tearDown(() => server.shutdown(grace: const Duration(seconds: 1)));

  test('a streamed answer is written chunk by chunk', () async {
    server = EngineServer.start(
      settings: local,
      routes: const [
        EngineRoute(methods: ['GET'], pattern: '/lines'),
      ],
      onRequest: (request) async {
        final sink = request.respondStream(
          200,
          headers: const [HeaderField(name: 'content-type', value: 'text/plain')],
        )!;
        for (var line = 0; line < 100; line++) {
          await sink.add(utf8.encode('line $line\n'));
        }
        await sink.close();
      },
    );
    final reply = await send(server: server, method: 'GET', path: '/lines');
    final status = reply.status;
    final body = reply.body;
    expect(status, 200);
    expect(body.split('\n'), hasLength(101));
    expect(body, startsWith('line 0\nline 1\n'));
  });

  test('a file answer is sent by the engine with its length', () async {
    final directory = await Directory.systemTemp.createTemp('engine');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/report.txt')..writeAsStringSync('quarterly numbers');
    server = EngineServer.start(
      settings: local,
      routes: const [
        EngineRoute(methods: ['GET'], pattern: '/report'),
      ],
      onRequest: (request) => request.respondFile(200, file.path),
    );
    final reply = await send(server: server, method: 'GET', path: '/report');
    final status = reply.status;
    final headers = reply.headers;
    final body = reply.body;
    expect(status, 200);
    expect(headers['content-length'], '17');
    expect(body, 'quarterly numbers');
  });

  test('a second answer leaves the streamed answer it follows alive', () async {
    final seconds = <Object?>[];
    server = EngineServer.start(
      settings: local,
      routes: const [
        EngineRoute(methods: ['GET'], pattern: '/lines'),
      ],
      onRequest: (request) async {
        final sink = request.respondStream(200)!;
        seconds
          ..add(request.respond(500))
          ..add(request.respondStream(500))
          ..add(request.respondFile(500, '/etc/hosts'));
        for (var chunk = 0; chunk < 64; chunk++) {
          await sink.add(Uint8List(16384));
        }
        await sink.close();
      },
    );
    final reply = await send(
      server: server,
      method: 'GET',
      path: '/lines',
    ).timeout(const Duration(seconds: 10));
    final status = reply.status;
    final body = reply.body;
    expect(status, 200);
    expect(body, hasLength(64 * 16384));
    expect(seconds, [EngineStatus.unknown, null, EngineStatus.unknown]);
  });

  test(
    'a route that throws after its streamed answer started cuts it short',
    () async {
      final errors = <Object>[];
      server = EngineServer.start(
        settings: local,
        routes: const [
          EngineRoute(methods: ['GET'], pattern: '/lines'),
        ],
        onRequest: (request) async {
          await request.respondStream(200)!.add(utf8.encode('first line\n'));
          throw StateError('the producer failed');
        },
        onError: (error, _) => errors.add(error),
      );
      await expectLater(
        send(server: server, method: 'GET', path: '/lines').timeout(const Duration(seconds: 5)),
        throwsA(isA<HttpException>()),
      );
      expect(errors.map((error) => '$error'), [
        'Bad state: the producer failed',
      ]);
    },
  );

  test('writes made without waiting arrive whole and in order', () async {
    server = EngineServer.start(
      settings: local,
      routes: const [
        EngineRoute(methods: ['GET'], pattern: '/blocks'),
      ],
      onRequest: (request) async {
        final sink = request.respondStream(200)!;
        await Future.wait([
          for (var block = 0; block < 64; block++) sink.add(Uint8List(16384)..fillRange(0, 16384, 0x30 + block)),
        ]);
        await sink.close();
      },
    );
    final reply = await send(
      server: server,
      method: 'GET',
      path: '/blocks',
    ).timeout(const Duration(seconds: 10));
    final status = reply.status;
    final body = reply.body;
    expect(status, 200);
    expect(body, hasLength(64 * 16384));
    expect(
      [
        for (var block = 0; block < 64; block++) body.codeUnitAt(block * 16384),
      ],
      [for (var block = 0; block < 64; block++) 0x30 + block],
    );
  });

  test('a write waiting for room fails once the server stops', () async {
    final writing = Completer<void>();
    final failure = Completer<Object>();
    server = EngineServer.start(
      settings: local,
      routes: const [
        EngineRoute(methods: ['GET'], pattern: '/flood'),
      ],
      onRequest: (request) async {
        final sink = request.respondStream(200)!;
        writing.complete();
        try {
          while (true) {
            await sink.add(Uint8List(65536));
          }
        } on Object catch (error) {
          failure.complete(error);
        }
      },
    );
    final client = await Socket.connect('127.0.0.1', server.port);
    addTearDown(client.destroy);
    client.add(utf8.encode('GET /flood HTTP/1.1\r\nHost: localhost\r\n\r\n'));
    await writing.future;
    await Future<void>.delayed(const Duration(milliseconds: 500));
    await server.shutdown(grace: const Duration(milliseconds: 100));
    expect(
      await failure.future.timeout(const Duration(seconds: 5)),
      isA<EngineClosedError>(),
    );
  });

  test('a status the engine does not send answers 500, the status in its log', () async {
    final logged = <LogRecord>[];
    server = EngineServer.start(
      settings: local,
      routes: const [
        EngineRoute(methods: ['GET'], pattern: '/<status>'),
      ],
      onRequest: (request) {
        final status = int.parse(request.head.params['status']!);
        switch (status) {
          case 99:
            request.respondStream(status);
          case 1000:
            request.respondFile(status, '/etc/hosts');
          default:
            request.respond(status);
        }
      },
      onLog: logged.add,
    );

    final statuses = <int>[];
    for (final status in [101, 199, 600, 65736, -4, 99, 1000, 299]) {
      statuses.add((await send(server: server, method: 'GET', path: '/$status')).status);
    }

    expect(statuses, [500, 500, 500, 500, 500, 500, 500, 299]);
    expect(
      logged.map((record) => record.fields['status']).toList(),
      [101, 199, 600, 65535, 0, 99, 1000],
    );
  });

  test('a header the engine cannot send answers 500 at once', () async {
    final errors = <Object>[];
    server = EngineServer.start(
      settings: local,
      routes: const [
        EngineRoute(methods: ['GET'], pattern: '/sync'),
        EngineRoute(methods: ['GET'], pattern: '/async'),
        EngineRoute(methods: ['GET'], pattern: '/stream'),
      ],
      onRequest: (request) async {
        const headers = [HeaderField(name: 'x-v', value: 'a\u007fb')];
        switch (request.head.path) {
          case '/sync':
            request.respond(200, headers: headers);
          case '/async':
            await Future<void>.delayed(const Duration(milliseconds: 10));
            request.respond(200, headers: headers);
          default:
            request.respondStream(200, headers: headers);
        }
      },
      onError: (error, _) => errors.add(error),
    );

    for (final path in ['/sync', '/async', '/stream']) {
      final reply = await send(
        server: server,
        method: 'GET',
        path: path,
      ).timeout(const Duration(seconds: 3));
      final status = reply.status;
      expect(status, 500, reason: path);
    }
    expect(errors, isEmpty);
  });
}
