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

import 'package:fiber_backend_services/src/engine/engine.dart';
import 'package:test/test.dart';

import '../support/http.dart';

void main() {
  late EngineServer server;

  tearDown(() => server.shutdown(grace: const Duration(seconds: 1)));

  test('a configuration the engine cannot serve stops the start', () {
    expect(
      () => EngineServer.start(
        settings: const EngineSettings(corsOrigins: ['*']),
        onRequest: (_) {},
      ),
      throwsA(
        isA<EngineStartError>().having(
          (error) => error.message,
          'message',
          contains('corsOrigins'),
        ),
      ),
    );
    server = EngineServer.start(settings: local, onRequest: (_) {});
  });

  test('every setting reaches the engine under a name it reads', () async {
    server = EngineServer.start(
      settings: const EngineSettings(
        address: '127.0.0.1',
        port: 0,
        isPortReused: false,
        maxConcurrentRequests: 64,
        maxConnections: 128,
        idleTimeout: Duration(seconds: 30),
        handshakeTimeout: Duration(seconds: 5),
        requestDeadline: Duration(seconds: 5),
        maxHeaders: 50,
        maxHeadBytes: 16384,
        maxConcurrentStreams: 32,
        corsOrigins: ['https://app.example.com'],
        trustedProxyHops: 1,
        poweredBy: 'engine',
        isFallback: false,
        fallbackMaxBodyBytes: 1 << 20,
        fallbackBodyTimeout: Duration(seconds: 10),
        goingAwayCode: 4000,
        isAccessLogged: false,
        metricsPrefix: 'scribe',
      ),
      routes: const [
        EngineRoute(methods: ['GET'], pattern: '/'),
      ],
      onRequest: (request) => request.respond(204),
    );
    final reply = await send(server: server, method: 'GET', path: '/');
    final status = reply.status;
    final headers = reply.headers;
    expect(status, 204);
    expect(headers['x-powered-by'], 'engine');
  });

  test('the files of a certificate reach the engine under their names', () {
    expect(
      () => EngineServer.start(
        settings: const EngineSettings(
          address: '127.0.0.1',
          port: 0,
          tls: EngineTls(
            certificatePath: '/missing/cert.pem',
            keyPath: '/missing/key.pem',
          ),
        ),
        onRequest: (_) {},
      ),
      throwsA(
        isA<EngineStartError>().having(
          (error) => error.message,
          'message',
          allOf(
            contains('TLS cannot be set up'),
            isNot(contains('unknown field')),
          ),
        ),
      ),
    );
    server = EngineServer.start(settings: local, onRequest: (_) {});
  });

  test(
    'a second shutdown waits for the first instead of freeing again',
    () async {
      final stopping = EngineServer.start(settings: local, onRequest: (_) {});
      final first = stopping.shutdown(grace: Duration.zero);
      final second = stopping.shutdown(grace: Duration.zero);
      await Future.wait([first, second]);
      await stopping.shutdown();
      server = EngineServer.start(settings: local, onRequest: (_) {});
    },
  );
}
