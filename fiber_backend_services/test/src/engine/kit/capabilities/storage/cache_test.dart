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

void main() {
  test('reads back the entry it writes, the value as it was written', () {
    const text = '{"v":{"b":1,"a":[true]},"e":1761000000000,"c":1500,"g":"7"}';
    final entry = CacheText.decode(text)!;
    expect(entry.valueJson, '{"b":1,"a":[true]}');
    expect(entry.cost, const Duration(microseconds: 1500));
    expect(entry.encode(), text);
    expect(CacheText.decode('{"v":1}'), isNull);
  });

  test('serves an entry until its expiry or its time to live', () {
    final expiresAt = DateTime.fromMicrosecondsSinceEpoch(10000, isUtc: true);
    final now = DateTime.fromMicrosecondsSinceEpoch(5000, isUtc: true);
    expect(
      cacheServedUntil(
        expiresAt: expiresAt,
        now: now,
        ttl: const Duration(microseconds: 4000),
        generation: 'g',
        current: 'g',
      ),
      DateTime.fromMicrosecondsSinceEpoch(9000, isUtc: true),
    );
    expect(
      cacheRefreshesEarly(
        now: now,
        expiresAt: expiresAt,
        cost: Duration.zero,
        beta: 1,
      ),
      isFalse,
    );
  });
}
