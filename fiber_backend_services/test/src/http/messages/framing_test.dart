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

import 'dart:convert';
import 'dart:io';

import 'package:fiber_backend_services/server.dart';
import 'package:test/test.dart';

import '../../support/serving.dart';

final class _Hello extends Get<void> {
  @override
  Result<Map<String, Object?>> call(RequestContext<void> context) => const Ok(value: {'message': 'hello world'});
}

final class _Streamed extends Get<void> {
  @override
  Response call(RequestContext<void> context) => Response.stream(
    body: Stream.fromIterable([
      utf8.encode('a'),
      utf8.encode('b'),
    ]),
  );
}

final class _Empty extends Get<void> {
  @override
  Result<void> call(RequestContext<void> context) => const Ok(value: null, status: 204);
}

late HttpServer _server;

Handler _framingOf(Handler handler) => (context) async {
  final response = await handler(context);
  return response.copyWith(
    headers: {'x-framing': response.headers['transfer-encoding'] ?? 'none'},
  );
};

Future<String> _raw(String request) async {
  final socket = await Socket.connect('127.0.0.1', _server.port);
  try {
    socket.write(request);
    final reply = StringBuffer();
    await for (final chunk in socket.cast<List<int>>().transform(
      latin1.decoder,
    )) {
      reply.write(chunk);
      if (reply.toString().contains('\r\n\r\n')) break;
    }
    return reply.toString().toLowerCase();
  } finally {
    socket.destroy();
  }
}

Future<String> _headers({required String method, required String path}) =>
    _raw('$method $path HTTP/1.1\r\nHost: x\r\nConnection: close\r\n\r\n');

void main() {
  setUpAll(() async {
    final table = RouteTable([
      ScribeRoute(pattern: '/hello', endpoints: Endpoints([_Hello()])),
      ScribeRoute(pattern: '/streamed', endpoints: Endpoints([_Streamed()])),
      ScribeRoute(pattern: '/empty', endpoints: Endpoints([_Empty()])),
    ]);
    final bare = routesByPath({
      '/not-modified': (_) => const Ok(value: null, status: 304).toResponse(),
      '/routed': (_) => Response(body: 'some text'),
      '/routed-stream': (_) => Response.stream(body: Stream.value(utf8.encode('a'))),
    });
    Future<Response> handler(RequestContext context) async {
      final response = await table.call(context);
      return identical(response, RouteTable.routeNotFound) ? bare(context) : response;
    }

    _server = await serve(
      handler.use(_framingOf),
      address: InternetAddress.loopbackIPv4,
      port: 0,
    );
  });

  tearDownAll(() => _server.close(force: true));

  group('HEAD', () {
    test('announces the length GET sends, through Endpoints', () async {
      expect(await _headers(method: 'GET', path: '/hello'), contains('content-length: 25'));
      expect(await _headers(method: 'HEAD', path: '/hello'), contains('content-length: 25'));
    });

    test(
      'announces the length GET sends, through the router',
      () async => expect(await _headers(method: 'HEAD', path: '/routed'), contains('content-length: 9')),
    );

    test('announces no length for a streamed GET', () async {
      expect(
        await _headers(method: 'GET', path: '/streamed'),
        isNot(contains('content-length')),
      );
      expect(
        await _headers(method: 'HEAD', path: '/streamed'),
        isNot(contains('content-length')),
      );
    });

    test('sets no framing header itself on a streamed answer', () async {
      expect(await _headers(method: 'HEAD', path: '/streamed'), contains('x-framing: none'));
      expect(
        await _headers(method: 'HEAD', path: '/routed-stream'),
        contains('x-framing: none'),
      );
    });

    test('leaves the connection usable for a GET after it', () async {
      final reply = await _raw(
        'HEAD /hello HTTP/1.1\r\nHost: x\r\n\r\n'
        'GET /hello HTTP/1.1\r\nHost: x\r\nConnection: close\r\n\r\n',
      );

      expect('http/1.1 200'.allMatches(reply).length, greaterThanOrEqualTo(1));
    });
  });

  group(
    'a response without a body',
    () => test('sends no content length on a 204 or a 304', () async {
      final empty = await _headers(method: 'GET', path: '/empty');
      final notModified = await _headers(method: 'GET', path: '/not-modified');

      expect(empty, startsWith('http/1.1 204'));
      expect(empty, isNot(contains('content-length')));
      expect(notModified, startsWith('http/1.1 304'));
      expect(notModified, isNot(contains('content-length')));
    }),
  );
}
