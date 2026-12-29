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

import 'package:fiber_backend_services/src/engine/services.dart';
import 'package:test/test.dart';

import '../../../support/valkey.dart';

void main() {
  group('slots', () {
    test('matches the slots Valkey gives the known keys', () {
      expect(valkeyKeySlot('123456789'), 12739);
      expect(valkeyKeySlot('{user:42}:name'), 15880);
      expect(valkeyKeySlot(42), valkeyKeySlot('42'));
      expect(valkeyCommandSlot(['GET', 'foo']), 12182);
      expect(valkeyCommandSlot(['PING']), isNull);
    });

    test('refuses keys that hash apart and a command of one node', () {
      expect(
        () => valkeyCommandSlot(['MGET', 'foo', 'bar']),
        throwsA(
          isA<ValkeyCommandFailure>().having(
            (f) => f.message,
            'message',
            startsWith('CROSSSLOT'),
          ),
        ),
      );
      expect(
        () => valkeyCommandSlot(['FLUSHDB']),
        throwsA(isA<ValkeyCommandFailure>()),
      );
    });
  });

  group('ValkeyClient', () {
    test('answers each kind of reply', () async {
      final client = await live();
      addTearDown(() => client.command(['DEL', 'engine-test:kinds']));

      expect(
        await client.command(['SET', 'engine-test:kinds', 'é', 'PX', 60000]),
        'OK',
      );
      expect(await client.command(['GET', 'engine-test:kinds']), 'é');
      expect(await client.command(['GET', 'engine-test:absent']), isNull);
      expect(
        await client.command(['INCRBY', 'engine-test:absent-count', 0]),
        0,
      );
      expect(
        await client.command([
          'EVAL',
          "return {1, 'two', redis.error_reply('E three')}",
          0,
        ]),
        [
          1,
          'two',
          isA<ValkeyCommandFailure>().having(
            (f) => f.message,
            'message',
            'E three',
          ),
        ],
      );
      await client.command(['DEL', 'engine-test:absent-count']);
    });

    test(
      'reads a value that is not UTF-8 with replacement characters',
      () async {
        final client = await live();
        addTearDown(() => client.command(['DEL', 'engine-test:bytes']));

        await client.command([
          'SET',
          'engine-test:bytes',
          [0xff, 0x41, 0xc3],
        ]);

        expect(
          await client.command(['GET', 'engine-test:bytes']),
          '\u{fffd}A\u{fffd}',
        );
      },
    );

    test('pipelines commands and fails with the first failure', () async {
      final client = await live();
      addTearDown(() => client.command(['DEL', 'engine-test:pipe']));

      expect(
        await client.pipeline([
          ['INCR', 'engine-test:pipe'],
          ['EXPIRE', 'engine-test:pipe', 60],
          ['GET', 'engine-test:pipe'],
        ]),
        [1, 1, '1'],
      );
      await expectLater(
        client.pipeline([
          ['INCR', 'engine-test:pipe'],
          ['HGET', 'engine-test:pipe', 'field'],
        ]),
        throwsA(
          isA<ValkeyCommandFailure>().having(
            (f) => f.message,
            'message',
            startsWith('WRONGTYPE'),
          ),
        ),
      );
      expect(await client.command(['GET', 'engine-test:pipe']), '2');
      expect(await client.pipeline(const []), isEmpty);
    });

    test('answers many commands in flight at once in order', () async {
      final client = await live();

      final replies = await Future.wait([
        for (var index = 0; index < 2000; index++) client.command(['ECHO', 'reply-$index']),
      ]);

      expect(replies, [
        for (var index = 0; index < 2000; index++) 'reply-$index',
      ]);
    });

    test(
      'refuses an argument that is neither text, integer nor bytes',
      () async {
        await expectLater(
          (await live()).command(['SET', 'engine-test:x', 1.5]),
          throwsArgumentError,
        );
      },
    );

    test('throws a StateError once closed', () async {
      final client = await ValkeyClient.initialize(ValkeyUrl.parse(valkeyTestUrl));
      await client.command(['PING']);

      await client.dispose();

      await expectLater(
        client.command(['PING']),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            'The Valkey client is closed.',
          ),
        ),
      );
    });

    test('fails with ValkeyUnavailable when nobody answers', () async {
      final client = await ValkeyClient.initialize(
        ValkeyUrl.parse(
          'valkey://127.0.0.1:${await freePort()}?connect_timeout_ms=200',
        ),
      );
      addTearDown(client.dispose);

      await expectLater(
        client.command(['PING']),
        throwsA(isA<ValkeyUnavailable>()),
      );
    });

    test('fails with ValkeyCommandFailure on refused credentials', () async {
      final target = Uri.parse(valkeyTestUrl);
      final client = await ValkeyClient.initialize(
        ValkeyUrl.parse('valkey://:wrong@${target.host}:${target.port}'),
      );
      addTearDown(client.dispose);

      await expectLater(
        client.command(['PING']),
        throwsA(isA<ValkeyCommandFailure>()),
      );
    });
  });
}
