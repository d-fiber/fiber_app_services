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

import '../../../../support/valkey.dart';

void main() {
  group('ValkeySubscriber', () {
    test('hands over each message published after it is ready', () async {
      final received = Completer<String>();
      final subscriber = ValkeySubscriber(
        ValkeyUrl.parse(valkeyTestUrl),
        'engine-test:news:*',
        (channel, payload) => received.complete('$channel $payload'),
      );
      addTearDown(subscriber.close);
      await subscriber.ready;

      await (await live()).command(['PUBLISH', 'engine-test:news:today', 'hello']);

      expect(
        await received.future.timeout(const Duration(seconds: 5)),
        'engine-test:news:today hello',
      );
    });

    test('fails ready when nobody answers, and once closed', () async {
      final broken = <ValkeyException>[];
      final down = ValkeySubscriber(
        ValkeyUrl.parse(
          'valkey://127.0.0.1:${await freePort()}?connect_timeout_ms=200',
        ),
        'engine-test:*',
        (channel, payload) {},
        onBroken: broken.add,
      );
      addTearDown(down.close);
      final up = ValkeySubscriber(
        ValkeyUrl.parse(valkeyTestUrl),
        'engine-test:*',
        (channel, payload) {},
      );
      await up.ready;

      await expectLater(down.ready, throwsA(isA<ValkeyUnavailable>()));
      expect(broken, isNotEmpty);
      await up.close();
      await expectLater(up.ready, throwsA(isA<ValkeyUnavailable>()));
    });
  });
}
