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

import 'package:fiber_backend_services/src/engine/kit.dart';
import 'package:test/test.dart';

/// Whether [origin] names [host] as `Uri` of Dart reads the origin, the
/// rule the kit reproduces; a port `Uri` cannot read names no host.
bool _isHostByUri({required String origin, required String host}) {
  final uri = Uri.tryParse(origin);
  if (uri == null || uri.host.isEmpty) return false;
  try {
    final authority = uri.hasPort ? '${uri.host}:${uri.port}' : uri.host;
    return authority == host.toLowerCase();
  } on FormatException {
    return false;
  }
}

/// Origins built from pieces that `Uri` reads in unusual ways.
List<String> _origins() {
  const schemes = ['https', 'http', 'HTTPS', 'ws', 'foo', '1x', ''];
  const users = ['', 'u:p@', 'a@b@', '[x]@'];
  const hosts = [
    'app.example.com',
    'App.Example.COM',
    '%41pp.example.com',
    'app%2eexample.com',
    'ÄPP.example.com',
    'a b',
    'x%',
    '[::1]',
    '[::FFFF:1.2.3.4]',
    '[fe80::1%eth0]',
    '[v1.x]',
    '[zz]',
    '',
  ];
  const ports = [
    '',
    ':',
    ':80',
    ':443',
    ':0',
    ':00443',
    ':+443',
    ':-0',
    ':0x1bb',
    ':8443',
    ':99999999999999999999',
  ];
  const ends = ['', '/', '?q', '#f', r'\x', ' '];
  return [
    'null',
    for (final scheme in schemes)
      for (final user in users)
        for (final host in hosts)
          for (final port in ports)
            for (final end in ends) '$scheme://$user$host$port$end',
  ];
}

void main() {
  group('isCrossSite', () {
    test('compares an origin with the host as Uri of Dart reads it', () {
      // Arrange
      const hosts = [
        'app.example.com',
        'app.example.com:8443',
        'app.example.com:80',
        'app.example.com:443',
        '::1',
        '::1:8443',
        '::ffff:1.2.3.4',
        'fe80::1%25eth0',
        '%c3%84pp.example.com',
        'a%20b',
        'app.example.com:0',
        'APP.example.com',
      ];
      final differences = <String>[];

      // Act
      for (final origin in _origins()) {
        for (final host in hosts) {
          final isCross = isCrossSite(
            method: 'POST',
            origin: origin,
            host: host,
          );
          if (isCross == _isHostByUri(origin: origin, host: host)) {
            differences.add('$origin -> $host');
          }
        }
      }

      // Assert
      expect(differences, isEmpty);
    });

    test('lets a safe method and a trusted origin through', () {
      // Arrange
      const origin = 'https://evil.example';

      // Act
      final isRead = isCrossSite(
        method: 'GET',
        site: 'cross-site',
        origin: origin,
      );
      final isSocket = isCrossSite(
        method: 'GET',
        site: 'cross-site',
        origin: origin,
        upgrade: 'WebSocket',
      );
      final isTrusted = isCrossSite(
        method: 'POST',
        site: 'cross-site',
        origin: origin,
        trusted: const [origin],
      );
      final isTraceCrossSite = isCrossSite(method: 'TRACE', site: 'same-site');

      // Assert
      expect(isRead, isFalse);
      expect(isSocket, isTrue);
      expect(isTrusted, isFalse);
      expect(isTraceCrossSite, isTrue);
    });
  });

  test('reads the proofs a request sends', () {
    expect(readBasicCredentials('Basic YWRhOnA6dw==')?.username, 'ada');
    expect(readBasicCredentials('Basic YWRhOnA6dw==')?.password, 'p:w');
    expect(readBasicCredentials('Basic YWRhOnA6dw'), isNull);
    expect(readBasicCredentials(null), isNull);
    expect(readBearerToken(authorization: 'Bearer abc'), 'abc');
    expect(
      readBearerToken(upgrade: 'websocket', protocols: 'scribe, bearer.xyz'),
      'xyz',
    );
    expect(readBearerToken(protocols: 'bearer.xyz'), isNull);
    expect(readCookies('name=ada; name=bo; theme="dark"'), {
      'name': 'ada',
      'theme': 'dark',
    });
  });
}
