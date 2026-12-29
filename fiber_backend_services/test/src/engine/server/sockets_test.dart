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
import 'dart:typed_data';

import 'package:fiber_backend_services/src/engine/engine.dart';
import 'package:test/test.dart';

import '../support/http.dart';

void main() {
  late EngineServer server;

  tearDown(() => server.shutdown(grace: const Duration(seconds: 1)));

  test('a socket the route accepts carries messages both ways', () async {
    final closed = Completer<Close>();
    server = EngineServer.start(
      settings: local,
      routes: const [
        EngineRoute(
          methods: [],
          pattern: '/feed',
          socket: EngineSocketOptions(protocols: ['scribe']),
        ),
      ],
      onRequest: (request) {
        final socket = request.acceptWebSocket()!;
        socket.messages.listen(socket.send);
        socket.done.then(closed.complete);
      },
    );
    final client = await WebSocket.connect(
      'ws://127.0.0.1:${server.port}/feed',
      protocols: ['bearer.token', 'scribe'],
    );
    expect(client.protocol, 'scribe');
    final echoes = StreamIterator(client);
    client.add('hello');
    expect(await echoes.moveNext(), isTrue);
    expect(echoes.current, 'hello');
    client.add(Uint8List.fromList([1, 2, 3]));
    expect(await echoes.moveNext(), isTrue);
    expect(echoes.current, [1, 2, 3]);
    await client.close(4000, 'bye');
    expect(await closed.future, const Close(code: 4000, reason: 'bye'));
  });

  test('a socket opened from another origin is refused before Dart', () async {
    server = EngineServer.start(
      settings: local,
      routes: const [EngineRoute(methods: [], pattern: '/feed', socket: EngineSocketOptions())],
      onRequest: (_) => fail('a refused opening must not reach Dart'),
    );
    await expectLater(
      WebSocket.connect(
        'ws://127.0.0.1:${server.port}/feed',
        headers: {'origin': 'https://evil.example'},
      ),
      throwsA(isA<WebSocketException>()),
    );
  });

  test('a second acceptance leaves the socket it follows alive', () async {
    server = EngineServer.start(
      settings: local,
      routes: const [EngineRoute(methods: [], pattern: '/feed', socket: EngineSocketOptions())],
      onRequest: (request) {
        expect(request.isAnswered, isFalse);
        final socket = request.acceptWebSocket()!;
        expect(request.isAnswered, isTrue);
        expect(request.acceptWebSocket(), isNull);
        expect(request.respond(500), EngineStatus.unknown);
        socket.messages.listen(socket.send);
      },
    );
    final client = await WebSocket.connect(
      'ws://127.0.0.1:${server.port}/feed',
    );
    final echoes = StreamIterator(client);
    client.add('hello');
    expect(
      await echoes.moveNext().timeout(const Duration(seconds: 5)),
      isTrue,
    );
    expect(echoes.current, 'hello');
    await client.close();
  });

  test('a socket whose messages are not read closes with 1008', () async {
    final closed = Completer<Close>();
    server = EngineServer.start(
      settings: local,
      routes: const [EngineRoute(methods: [], pattern: '/feed', socket: EngineSocketOptions())],
      onRequest: (request) => request.acceptWebSocket()!.done.then(closed.complete),
    );
    final client = await WebSocket.connect(
      'ws://127.0.0.1:${server.port}/feed',
    );
    for (var message = 0; message < 1100; message++) {
      client.add('message $message');
    }
    await client.drain<void>().timeout(const Duration(seconds: 5));
    expect(client.closeCode, 1008);
    expect((await closed.future).code, 1008);
  });

  test(
    'a close code a socket may not send is refused before the engine',
    () async {
      final refused = <int>[];
      server = EngineServer.start(
        settings: local,
        routes: const [EngineRoute(methods: [], pattern: '/feed', socket: EngineSocketOptions())],
        onRequest: (request) {
          final socket = request.acceptWebSocket()!;
          for (final code in [999, 1004, 1005, 1006, 1015, 5000, 66536]) {
            expect(() => socket.close(code: code), throwsArgumentError);
            refused.add(code);
          }
          socket.close(code: 4001, reason: 'done');
        },
      );
      final client = await WebSocket.connect(
        'ws://127.0.0.1:${server.port}/feed',
      );
      await client.drain<void>().timeout(const Duration(seconds: 5));
      expect(client.closeCode, 4001);
      expect(refused, [999, 1004, 1005, 1006, 1015, 5000, 66536]);
    },
  );

  test(
    'the fallback hands an opening to Dart, which bounds its messages',
    () async {
      server = EngineServer.start(
        settings: const EngineSettings(
          address: '127.0.0.1',
          port: 0,
          isAccessLogged: false,
          isFallback: true,
        ),
        onRequest: (request) {
          if (!request.head.isWebSocketOpened) {
            request.respond(200);
            return;
          }
          final socket = request.acceptWebSocket(maxMessageBytes: 8)!;
          socket.messages.listen(socket.send);
        },
      );
      final client = await WebSocket.connect(
        'ws://127.0.0.1:${server.port}/anywhere',
        headers: {'origin': 'https://elsewhere.example'},
      );
      final echoes = StreamIterator(client);
      client.add('12345678');
      expect(await echoes.moveNext(), isTrue);
      expect(echoes.current, '12345678');
      client.add('123456789');
      while (await echoes.moveNext().timeout(const Duration(seconds: 5))) {}
      expect(client.closeCode, 1009);
    },
  );

  test('a plain request to a route without sockets opens nothing', () async {
    final opens = <bool>[];
    server = EngineServer.start(
      settings: local,
      routes: const [
        EngineRoute(methods: ['GET'], pattern: '/feed'),
      ],
      onRequest: (request) {
        opens.add(request.head.isWebSocketOpened);
        expect(request.acceptWebSocket(), isNull);
        request.respond(204);
      },
    );
    final reply = await send(server: server, method: 'GET', path: '/feed');
    final status = reply.status;
    expect(status, 204);
    expect(opens, [false]);
  });

  test('a message past the queued bytes it was accepted with is full, '
      'and text sent as UTF-8 bytes arrives as text', () async {
    final statuses = <EngineStatus>[];
    server = EngineServer.start(
      settings: local,
      routes: const [EngineRoute(methods: [], pattern: '/feed', socket: EngineSocketOptions())],
      onRequest: (request) {
        final socket = request.acceptWebSocket(maxQueuedBytes: 16)!;
        statuses
          ..add(socket.send('x' * 17))
          ..add(socket.sendUtf8Text(Uint8List.fromList('héllo'.codeUnits)))
          ..add(socket.sendUtf8Text(Uint8List.fromList([0x68, 0xc3, 0xa9])));
      },
    );
    final client = await WebSocket.connect(
      'ws://127.0.0.1:${server.port}/feed',
    );
    expect(await client.first.timeout(const Duration(seconds: 5)), 'hé');
    expect(statuses, [
      EngineStatus.full,
      EngineStatus.invalid,
      EngineStatus.ok,
    ]);
  });

  test('a bound of zero is refused before the engine', () async {
    server = EngineServer.start(
      settings: local,
      routes: const [EngineRoute(methods: [], pattern: '/feed', socket: EngineSocketOptions())],
      onRequest: (request) {
        expect(
          () => request.acceptWebSocket(pingInterval: Duration.zero),
          throwsArgumentError,
        );
        expect(
          () => request.acceptWebSocket(maxQueuedBytes: 0),
          throwsArgumentError,
        );
        request.acceptWebSocket()!.close(code: 4000, reason: 'done');
      },
    );
    final client = await WebSocket.connect(
      'ws://127.0.0.1:${server.port}/feed',
    );
    await client.drain<void>().timeout(const Duration(seconds: 5));
    expect(client.closeCode, 4000);
  });
}
