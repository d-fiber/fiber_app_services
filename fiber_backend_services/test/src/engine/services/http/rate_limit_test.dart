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

void main() {
  test('counts the calls of a bucket and blocks it past its limit', () async {
    final client = await live();
    final limits = ValkeyRateLimits(client);
    final bucket = 'bucket-${DateTime.now().microsecondsSinceEpoch}';
    Future<ValkeyRateVerdict> hit() => limits.hit(
      prefix: 'engine-test:',
      limitKey: 'tries',
      bucket: bucket,
      limit: 2,
      window: const Duration(minutes: 1),
      penalty: const Duration(seconds: 3),
      maxPenalty: const Duration(minutes: 1),
      strikeMemory: const Duration(minutes: 5),
    );
    final first = await hit();
    expect(first.isAllowed, true);
    expect(first.remaining, 1);
    expect((await hit()).isAllowed, isTrue);
    final third = await hit();
    expect(third.isAllowed, isFalse);
    expect(third.wait, const Duration(seconds: 3));
    expect(
      await client.command(['HGET', 'engine-test:rl:tries:$bucket', 's']),
      '1',
    );
    await client.command(['DEL', 'engine-test:rl:tries:$bucket']);
  });

  test('peeks without counting and gives a call back', () async {
    final client = await live();
    final limits = ValkeyRateLimits(client);
    final bucket = 'bucket-${DateTime.now().microsecondsSinceEpoch}';
    const window = Duration(minutes: 1);
    final peeked = await limits.peek(
      prefix: 'engine-test:',
      limitKey: 'peek',
      bucket: bucket,
      limit: 3,
      window: window,
    );
    expect(peeked.isAllowed, true);
    expect(peeked.remaining, 3);
    await limits.hit(
      prefix: 'engine-test:',
      limitKey: 'peek',
      bucket: bucket,
      limit: 3,
      window: window,
      penalty: const Duration(seconds: 1),
      maxPenalty: const Duration(seconds: 1),
      strikeMemory: const Duration(seconds: 1),
    );
    await limits.refund(
      prefix: 'engine-test:',
      limitKey: 'peek',
      bucket: bucket,
      limit: 3,
      window: window,
    );
    final after = await limits.peek(
      prefix: 'engine-test:',
      limitKey: 'peek',
      bucket: bucket,
      limit: 3,
      window: window,
    );
    expect(after.remaining, 3);
  });
}
