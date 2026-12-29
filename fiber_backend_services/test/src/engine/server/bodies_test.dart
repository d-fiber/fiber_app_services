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

  test(
    'a small body comes with the request and a large one is read by chunks',
    () async {
      server = EngineServer.start(
        settings: local,
        routes: const [
          EngineRoute(methods: ['POST'], pattern: '/count'),
        ],
        onRequest: (request) async {
          final body = await request.readBody();
          request.respond(200, body: utf8.encode('${body.length}'));
        },
      );
      expect((await send(server: server, method: 'POST', path: '/count', body: [1, 2, 3])).body, '3');
      final large = Uint8List(300000);
      expect((await send(server: server, method: 'POST', path: '/count', body: large)).body, '300000');
    },
  );

  test(
    'a declared body past the bound of the route is refused before Dart',
    () async {
      server = EngineServer.start(
        settings: local,
        routes: const [
          EngineRoute(methods: ['POST'], pattern: '/small', maxBodyBytes: 10),
        ],
        onRequest: (_) => fail('the declared length is refused first'),
      );
      final reply = await send(
        server: server,
        method: 'POST',
        path: '/small',
        body: Uint8List(11),
      );
      final status = reply.status;
      expect(status, 413);
    },
  );

  test(
    'the fallback takes the body bound of the settings',
    () async {
      // Arrange
      server = EngineServer.start(
        settings: const EngineSettings(
          address: '127.0.0.1',
          port: 0,
          isAccessLogged: false,
          isFallback: true,
          fallbackMaxBodyBytes: 10,
          fallbackBodyTimeout: Duration(seconds: 5),
        ),
        onRequest: (request) async {
          final body = await request.readBody();
          request.respond(200, body: utf8.encode('${body.length}'));
        },
      );

      // Act
      final within = await send(server: server, method: 'POST', path: '/anywhere', body: Uint8List(10));
      final past = await send(server: server, method: 'POST', path: '/anywhere', body: Uint8List(11));

      // Assert
      expect(within.body, '10');
      expect(past.status, 413);
    },
  );

  test(
    'a chunked body growing past the bound fails its read in Dart',
    () async {
      final failure = Completer<BodyErrorReason>();
      server = EngineServer.start(
        settings: local,
        routes: const [
          EngineRoute(methods: ['POST'], pattern: '/small', maxBodyBytes: 10),
        ],
        onRequest: (request) async {
          try {
            await request.readBody();
            request.respond(200);
          } on EngineBodyError catch (error) {
            failure.complete(error.reason);
            request.respond(413);
          }
        },
      );
      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      final request = await client.post('127.0.0.1', server.port, '/small');
      request
        ..headers.chunkedTransferEncoding = true
        ..add(Uint8List(8))
        ..add(Uint8List(8));
      final response = await request.close();
      await response.drain<void>();
      expect(response.statusCode, 413);
      expect(await failure.future, BodyErrorReason.tooLarge);
    },
  );

  test('a body read after the answer fails instead of waiting', () async {
    final failures = Completer<Object>();
    server = EngineServer.start(
      settings: local,
      routes: const [
        EngineRoute(methods: ['POST'], pattern: '/count'),
      ],
      onRequest: (request) async {
        request.respond(202);
        try {
          await request.readBody().timeout(const Duration(seconds: 3));
          failures.complete('read');
        } on Object catch (error) {
          failures.complete(error);
        }
      },
    );
    final reply = await send(
      server: server,
      method: 'POST',
      path: '/count',
      body: Uint8List(300000),
    );
    final status = reply.status;
    expect(status, 202);
    expect(await failures.future, isA<EngineClosedError>());
  });

  test('a body is read once, whole or streamed', () async {
    server = EngineServer.start(
      settings: local,
      routes: const [
        EngineRoute(methods: ['POST'], pattern: '/count'),
      ],
      onRequest: (request) async {
        final first = await request.readBody();
        final second = await request.readBody().then(
          (body) => 'read ${body.length}',
          onError: (Object error) => '${error.runtimeType}',
        );
        request.respond(200, body: utf8.encode('${first.length} $second'));
      },
    );
    expect(
      (await send(server: server, method: 'POST', path: '/count', body: [1, 2, 3])).body,
      '3 StateError',
    );
    expect(
      (await send(server: server, method: 'POST', path: '/count', body: Uint8List(300000))).body,
      '300000 StateError',
    );
  });

  test('a bound set in Dart is kept by the engine as the body arrives', () async {
    final bounds = <String, BodyBound>{};
    server = EngineServer.start(
      settings: local,
      routes: const [
        EngineRoute(methods: ['POST'], pattern: '/up'),
      ],
      onRequest: (request) async {
        final max = int.parse(request.head.query!);
        final bound = request.bound(maxBytes: max, timeout: const Duration(seconds: 30));
        bounds['${request.head.isBodyStreamed} $max'] = bound;
        if (bound == BodyBound.tooLarge) {
          request.respond(413);
          return;
        }
        try {
          final body = await request.readBody();
          request.respond(200, body: utf8.encode('${body.length}'));
        } on EngineBodyError catch (error) {
          request.respond(error.reason == BodyErrorReason.tooLarge ? 413 : 400);
        }
      },
    );

    final small = (await send(server: server, method: 'POST', path: '/up?10', body: Uint8List(11))).status;
    final fits = (await send(server: server, method: 'POST', path: '/up?11', body: Uint8List(11))).status;
    final declared = (await send(server: server, method: 'POST', path: '/up?100000', body: Uint8List(100001))).status;
    final streamed = (await send(server: server, method: 'POST', path: '/up?200000', body: Uint8List(100001))).status;

    expect([small, fits, declared, streamed], [413, 200, 413, 200]);
    expect(bounds, {
      'false 10': BodyBound.tooLarge,
      'false 11': BodyBound.kept,
      'true 100000': BodyBound.tooLarge,
      'true 200000': BodyBound.tightened,
    });
  });

  test('a chunked body past a bound set in Dart fails its read', () async {
    final failure = Completer<BodyErrorReason>();
    final bound = Completer<BodyBound>();
    server = EngineServer.start(
      settings: local,
      routes: const [
        EngineRoute(methods: ['POST'], pattern: '/up'),
      ],
      onRequest: (request) async {
        bound.complete(request.bound(maxBytes: 10, timeout: const Duration(seconds: 30)));
        try {
          await request.readBody();
          request.respond(200);
        } on EngineBodyError catch (error) {
          failure.complete(error.reason);
          request.respond(413);
        }
      },
    );
    final client = HttpClient();
    addTearDown(() => client.close(force: true));
    final request = await client.post('127.0.0.1', server.port, '/up');
    request
      ..headers.chunkedTransferEncoding = true
      ..add(Uint8List(8))
      ..add(Uint8List(8));
    final response = await request.close();
    await response.drain<void>();

    expect(response.statusCode, 413);
    expect(await bound.future, BodyBound.tightened);
    expect(await failure.future, BodyErrorReason.tooLarge);
  });
}
