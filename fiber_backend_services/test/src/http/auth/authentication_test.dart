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
import 'package:meta/meta.dart';
import 'package:test/test.dart';

import '../../support/serving.dart';

final class _User {
  final String name;

  const _User(this.name);
}

/// The status and the body of an answer.
@immutable
final class _Called {
  final int status;
  final String body;

  const _Called({required this.status, required this.body});

  @override
  bool operator ==(Object other) => other is _Called && other.status == status && other.body == body;

  @override
  int get hashCode => Object.hash(status, body);

  @override
  String toString() => '$status $body';
}

/// A request of a page: its method and its headers.
final class _Asked {
  final String method;
  final Map<String, String> headers;

  const _Asked({required this.method, required this.headers});
}

Future<_Called> _call({required Handler handler, required Map<String, String> headers}) async {
  final server = await serve(handler, address: InternetAddress.loopbackIPv4, port: 0);
  final client = HttpClient();
  try {
    final request = await client.get('127.0.0.1', server.port, '/');
    headers.forEach(request.headers.set);
    final response = await request.close();
    return _Called(status: response.statusCode, body: await utf8.decodeStream(response));
  } finally {
    client.close(force: true);
    await server.close(force: true);
  }
}

Response _greet(RequestContext context) => Response(body: 'hello ${context.read<_User>().name}');

String _basic(String credentials) => 'Basic ${base64Encode(utf8.encode(credentials))}';

void main() {
  group('basicAuthentication', () {
    final handler = _greet.use(
      basicAuthentication<_User>(
        authenticator: (_, username, password) async => password == 'p:w' ? _User(username) : null,
      ),
    );

    test(
      'provides the user of valid credentials',
      () async => expect(
        await _call(handler: handler, headers: {'Authorization': _basic('ada:p:w')}),
        const _Called(status: 200, body: 'hello ada'),
      ),
    );

    test(
      'answers 401 without, with wrong or with undecodable credentials',
      () async {
        for (final headers in [
          <String, String>{},
          {'Authorization': _basic('ada:nope')},
          {'Authorization': _basic('no colon')},
          {'Authorization': 'Basic %%%'},
          {'Authorization': 'Bearer token'},
        ]) {
          expect(
            (await _call(handler: handler, headers: headers)).status,
            401,
            reason: '$headers',
          );
        }
      },
    );
  });

  group('bearerAuthentication', () {
    final handler = _greet.use(
      bearerAuthentication<_User>(
        authenticator: (_, token) async => token == 'good' ? const _User('ada') : null,
        applies: (context) async => context.request.headers['x-public'] == null,
      ),
    );

    test(
      'provides the user of a valid token',
      () async => expect(
        await _call(handler: handler, headers: {'Authorization': 'Bearer good'}),
        const _Called(status: 200, body: 'hello ada'),
      ),
    );

    test(
      'reads the token of a WebSocket upgrade in its subprotocols',
      () async {
        expect(
          await _call(
            handler: handler,
            headers: {
              'Upgrade': 'websocket',
              'Sec-WebSocket-Protocol': 'scribe, bearer.good',
            },
          ),
          const _Called(status: 200, body: 'hello ada'),
        );
        expect(
          (await _call(
            handler: handler,
            headers: {
              'Sec-WebSocket-Protocol': 'scribe, bearer.good',
            },
          )).status,
          401,
        );
      },
    );

    test('answers 401 without or with a wrong token', () async {
      expect((await _call(handler: handler, headers: {})).status, 401);
      expect((await _call(handler: handler, headers: {'Authorization': 'Bearer bad'})).status, 401);
    });

    test('answers 401 with the JSON of an unauthenticated refusal', () async {
      expect(jsonDecode((await _call(handler: handler, headers: {})).body), {
        'error': {
          'kind': 'unauthenticated',
          'message': 'This request carries no credentials that read.',
        },
      });
      expect(
        jsonDecode((await _call(handler: handler, headers: {'Authorization': 'Bearer bad'})).body),
        {
          'error': {
            'kind': 'unauthenticated',
            'message': 'These credentials belong to no one.',
          },
        },
      );
    });

    test('lets a request through when it does not apply', () async {
      Response public(RequestContext context) => Response(body: 'open');

      expect(
        await _call(
          handler: public.use(
            bearerAuthentication<_User>(
              authenticator: (_, _) async => null,
              applies: (_) async => false,
            ),
          ),
          headers: {},
        ),
        const _Called(status: 200, body: 'open'),
      );
    });
  });

  group('cookieAuthentication', () {
    final handler = _greet.use(
      cookieAuthentication<_User>(
        authenticator: (_, cookies) async => cookies['session'] == 'a=b' ? _User(cookies['name']!) : null,
      ),
    );

    test(
      'provides the user of valid cookies, values holding = included',
      () async => expect(
        await _call(handler: handler, headers: {'Cookie': 'name=ada; session=a=b'}),
        const _Called(status: 200, body: 'hello ada'),
      ),
    );

    test('answers 401 without or with wrong cookies', () async {
      expect((await _call(handler: handler, headers: {})).status, 401);
      expect((await _call(handler: handler, headers: {'Cookie': 'session=x'})).status, 401);
    });

    test('refuses a page of another site that changes something', () async {
      var asked = 0;
      Environment.current = Environment({
        'CORS_ORIGINS': 'https://app.example.com',
      });
      addTearDown(() => Environment.current = Environment({}));
      final guarded = _greet.use(
        cookieAuthentication<_User>(
          authenticator: (_, _) async {
            asked++;
            return const _User('ada');
          },
        ),
      );
      Future<int> status({required String method, required Map<String, String> headers}) async {
        final reply = await send(
          guarded,
          method: method,
          path: '/',
          headers: {'cookie': 'session=s', ...headers},
        );
        return reply.status;
      }

      for (final request in [
        const _Asked(
          method: 'POST',
          headers: {'sec-fetch-site': 'cross-site', 'origin': 'https://evil.test'},
        ),
        const _Asked(
          method: 'DELETE',
          headers: {'sec-fetch-site': 'same-site', 'origin': 'https://x.example.com'},
        ),
        const _Asked(method: 'PUT', headers: {'sec-fetch-site': 'cross-site', 'origin': 'null'}),
        const _Asked(method: 'PATCH', headers: {'sec-fetch-site': 'cross-site'}),
        const _Asked(method: 'POST', headers: {'origin': 'https://evil.test', 'host': 'api.example.com'}),
      ]) {
        expect(
          await status(method: request.method, headers: request.headers),
          403,
          reason: '${request.method} ${request.headers}',
        );
      }
      expect(asked, 0);

      for (final request in [
        const _Asked(method: 'POST', headers: {'sec-fetch-site': 'same-origin'}),
        const _Asked(method: 'POST', headers: <String, String>{}),
        const _Asked(
          method: 'POST',
          headers: {
            'sec-fetch-site': 'cross-site',
            'origin': 'https://app.example.com',
          },
        ),
        const _Asked(
          method: 'POST',
          headers: {'origin': 'https://api.example.com', 'host': 'api.example.com'},
        ),
        const _Asked(
          method: 'GET',
          headers: {'sec-fetch-site': 'cross-site', 'origin': 'https://evil.test'},
        ),
      ]) {
        expect(
          await status(method: request.method, headers: request.headers),
          200,
          reason: '${request.method} ${request.headers}',
        );
      }
    });

    test('does not check a request it does not apply to', () async {
      final unchecked = _greet.use(
        cookieAuthentication<_User>(
          authenticator: (_, _) async => null,
          applies: (_) async => false,
        ),
      );

      final reply = await send(
        unchecked.use(provider<_User>((_) => const _User('guest'))),
        method: 'POST',
        path: '/',
        headers: {
          'sec-fetch-site': 'cross-site',
          'origin': 'https://evil.test',
        },
      );

      expect(reply.status, 200);
    });
  });
}
