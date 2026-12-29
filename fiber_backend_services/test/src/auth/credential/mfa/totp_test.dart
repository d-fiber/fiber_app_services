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

import 'package:fiber_backend_services/src/auth/crypto/sealed_box.dart';
import 'package:fiber_backend_services/src/engine/kit.dart' show totpCode, totpMatchingStep;
import 'package:test/test.dart';

final _rfcSecret = utf8.encode('12345678901234567890');

void main() {
  test('gives the codes of the test vectors of RFC 6238, cut to six digits', () {
    // Arrange
    const vectors = {
      59: '287082',
      1111111109: '081804',
      1111111111: '050471',
      1234567890: '005924',
      2000000000: '279037',
    };

    // Act
    final codes = {for (final seconds in vectors.keys) seconds: totpCode(secret: _rfcSecret, step: seconds ~/ 30)};

    // Assert
    expect(codes, vectors);
  });

  test('accepts the step before and after, and nothing further', () {
    // Arrange
    final now = DateTime.utc(2026, 10, 11, 12);
    final step = now.millisecondsSinceEpoch ~/ 30000;

    // Act
    final matched =
        [
              -1,
              0,
              1,
              2,
            ]
            .map(
              (offset) => totpMatchingStep(
                secret: _rfcSecret,
                code: totpCode(secret: _rfcSecret, step: step + offset),
                now: now,
              ),
            )
            .toList();

    // Assert
    expect(matched, [step - 1, step, step + 1, null]);
    expect(totpMatchingStep(secret: _rfcSecret, code: '12345', now: now), isNull);
  });

  test('opens a sealed secret only for its own context and key', () {
    // Arrange
    final box = SealedBox(secret: 'a-token-secret-of-at-least-32-characters!!', purpose: 'totp v1');

    // Act
    final sealed = box.seal(plain: _rfcSecret, context: 'account:1');

    // Assert
    expect(box.unseal(sealed: sealed, context: 'account:1'), _rfcSecret);
    expect(box.unseal(sealed: sealed, context: 'account:2'), isNull);
    expect(
      SealedBox(
        secret: 'another-token-secret-of-32-characters!!!',
        purpose: 'totp v1',
      ).unseal(sealed: sealed, context: 'account:1'),
      isNull,
    );
    final bytes = base64Url.decode(sealed)..[20] ^= 1;
    expect(box.unseal(sealed: base64Url.encode(bytes), context: 'account:1'), isNull);
    expect(box.unseal(sealed: 'not base64 at all', context: 'account:1'), isNull);
    expect(box.seal(plain: _rfcSecret, context: 'account:1'), isNot(sealed));
  });
}
