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

import 'package:fiber_backend_services/src/engine/kit.dart' show AddressRefusal;
import 'package:fiber_backend_services/src/engine/services.dart';
import 'package:test/test.dart';

void main() {
  group('ValkeyUrl', () {
    test('reads an address as scribe read it in Dart', () {
      final url = ValkeyUrl.parse(
        'valkey+sentinel://:secret@s1,s2:26380,10.0.0.3/2'
        '?master=main&sentinel_user=watcher&sentinel_password=watch',
      );

      expect(url.topology, ValkeyTopology.sentinel);
      expect(url.nodes, [
        const ValkeyNode('s1', port: 26379),
        const ValkeyNode('s2', port: 26380),
        const ValkeyNode('10.0.0.3', port: 26379),
      ]);
      expect(url.master, 'main');
      expect(url.database, 2);
      expect(url.password, 'secret');
      expect(url.sentinelUsername, 'watcher');
      expect(url.sentinelPassword, 'watch');
      expect(url.pool, 4);
      expect(url.timeout, const Duration(seconds: 2));
      expect(url.connectTimeout, const Duration(seconds: 5));
    });

    test('refuses an address with what the variable must be', () {
      expect(
        () => ValkeyUrl.parse('valkey://valkey?pool=0', variable: 'QUEUE_URL'),
        throwsA(
          isA<AddressRefusal>()
              .having((r) => r.variable, 'variable', 'QUEUE_URL')
              .having((r) => r.expected, 'expected', 'a pool from 1 to 64')
              .having((r) => r.unsupportedScheme, 'unsupportedScheme', isFalse),
        ),
      );
      expect(
        () => ValkeyUrl.parse('http://valkey'),
        throwsA(
          isA<AddressRefusal>().having(
            (r) => r.unsupportedScheme,
            'unsupportedScheme',
            isTrue,
          ),
        ),
      );
      expect(
        () => ValkeyUrl.parse('valkey://:secret@cache.example.com'),
        throwsA(
          isA<AddressRefusal>().having(
            (r) => r.expected,
            'expected',
            startsWith('a valkeys:// address'),
          ),
        ),
      );
    });

    test('divides the pool, derives addresses and keeps the prefix', () {
      final url = ValkeyUrl.parse(
        'valkey+sentinel://:secret@s1/3?master=main&prefix=staging-&pool=8',
        sharedBy: 3,
      );

      expect(url.pool, 3);
      expect(url.prefix, 'staging-');
      final master = url.at(const ValkeyNode('10.0.0.9', port: 6380));
      expect(master.topology, ValkeyTopology.server);
      expect(master.host, '10.0.0.9');
      expect(master.port, 6380);
      expect(master.database, 3);
      expect(master.prefix, 'staging-');
      expect(url.dedicated(const Duration(seconds: 7)).timeout.inSeconds, 7);
      expect(url.sentinelAt(url.nodes.first).database, 0);
      expect(url.at(const ValkeyNode('203.0.113.7', port: 6379)).exposesPassword, isTrue);
    });

    test('trusts only the servers it may follow', () {
      final url = ValkeyUrl.parse(
        'valkeys+cluster://:secret@node-1.cache.example.com:6379',
      );

      expect(
        url.trusts(const ValkeyNode('node-2.cache.example.com', port: 6379)),
        isTrue,
      );
      expect(url.trusts(const ValkeyNode('10.0.0.7', port: 6379)), isTrue);
      expect(url.trusts(const ValkeyNode('attacker.test', port: 6379)), isFalse);
      expect(ValkeyUrl.speaks('valkeys+cluster'), isTrue);
      expect(ValkeyUrl.speaks('sqs'), isFalse);
    });
  });
}
