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

import 'package:fiber_backend_services/src/engine/services.dart';
import 'package:test/test.dart';

import '../../support/valkey.dart';

void main() => test('takes a key once and replays the answer it kept', () async {
  final keys = IdempotencyKeys(await live());
  final key = keys.keyOf(
    prefix: 'engine-test:',
    account: '42',
    address: '1.2.3.4',
    method: 'POST',
    target: '/x?',
    presented: '${DateTime.now().microsecondsSinceEpoch}',
  );
  expect(await keys.take(key: key, fingerprint: 'f'), isA<IdempotencyTaken>());
  expect(await keys.take(key: key, fingerprint: 'f'), isA<IdempotencyHandling>());
  await keys.settle(
    key: key,
    fingerprint: 'f',
    status: 201,
    headers: const [
      HeaderField(name: 'x-b', value: '2'),
      HeaderField(name: 'x-a', value: '1'),
    ],
    answer: [0, 1],
  );
  final replay = await keys.take(key: key, fingerprint: 'f') as IdempotencyReplay;
  expect(replay.status, 201);
  expect(replay.headers, const [HeaderField(name: 'x-b', value: '2'), HeaderField(name: 'x-a', value: '1')]);
  expect(replay.answer, [0, 1]);
  expect(await keys.take(key: key, fingerprint: 'g'), isA<IdempotencyOtherBody>());
  await keys.forget(key);
  expect(await keys.take(key: key, fingerprint: 'f'), isA<IdempotencyTaken>());
  await keys.forget(key);
});
