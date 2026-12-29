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

const String fromDart =
    r'$argon2id$v=19$m=64,t=1,p=1$I62PX7etxnE7UJVXaAJncA$+ixSqDkHpBn3wARLB2Zp+pVN9G3PqlcozeBpz02iCMA';

void main() {
  test('verifies a password scribe hashed in pure Dart', () {
    expect(verifyPassword(password: 'a long password', encoded: fromDart), isTrue);
    expect(verifyPassword(password: 'another password', encoded: fromDart), isFalse);
  });

  test('hashes with the given cost and a fresh salt', () {
    final first = hashPassword('p', memoryKib: 64, iterations: 1);
    final second = hashPassword('p', memoryKib: 64, iterations: 1);
    expect(first, startsWith(r'$argon2id$v=19$m=64,t=1,p=1$'));
    expect(first, isNot(second));
    expect(verifyPassword(password: 'p', encoded: second), isTrue);
  });

  test('asks a new hash for another cost or a malformed string', () {
    expect(
      passwordNeedsRehash(encoded: fromDart, memoryKib: 64, iterations: 1),
      isFalse,
    );
    expect(
      passwordNeedsRehash(encoded: fromDart, memoryKib: 19456, iterations: 2),
      isTrue,
    );
    expect(passwordNeedsRehash(encoded: 'nope', memoryKib: 64, iterations: 1), isTrue);
    expect(verifyPassword(password: 'p', encoded: 'nope'), isFalse);
  });

  test(
    'refuses a cost Argon2 refuses as a setting',
    () => expect(
      () => hashPassword('p', memoryKib: 1, iterations: 1),
      throwsA(
        isA<KitFailure>().having((f) => f.kind, 'kind', KitFailureKind.setting),
      ),
    ),
  );
}
