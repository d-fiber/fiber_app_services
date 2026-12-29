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

import 'package:fiber_backend_services/src/engine/kit.dart';
import 'package:test/test.dart';

final List<int> rfcSecret = utf8.encode('12345678901234567890');

void main() {
  test('gives the codes of RFC 6238 and those scribe gave in Dart', () {
    for (final MapEntry(key: step, value: code) in {
      1: '287082',
      37037036: '081804',
      41152263: '005924',
      66666666: '279037',
      0: '755224',
      -1: '094451',
      1 << 40: '445672',
    }.entries) {
      expect(
        totpCode(secret: rfcSecret, step: step),
        code,
        reason: 'step $step',
      );
    }
    expect(totpCode(secret: const [], step: 5), '435986');
  });

  test('finds the step of a code within one step of now', () {
    final now = DateTime.fromMillisecondsSinceEpoch(
      1760000000 * 1000,
      isUtc: true,
    );
    const step = 58666666;
    for (final offset in [-1, 0, 1]) {
      expect(
        totpMatchingStep(
          secret: rfcSecret,
          code: totpCode(secret: rfcSecret, step: step + offset),
          now: now,
        ),
        step + offset,
      );
    }
    expect(
      totpMatchingStep(
        secret: rfcSecret,
        code: totpCode(secret: rfcSecret, step: step + 2),
        now: now,
      ),
      isNull,
    );
    expect(totpMatchingStep(secret: rfcSecret, code: '12345', now: now), isNull);
  });
}
