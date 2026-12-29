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

const secret = 'whsec_MfKQ9r8GKYqrTwjUPD8ILPZIo2LaLaSw';
const id = 'msg_p5jXN8AQM9LWM0D4loKWxJek';
const body = '{"test": 2432232314}';
const signature = 'v1,g0hM9SsE+OTPJTGt/tmIKtSyZlE3uFJELVlNIOLJ1OE=';

final sentAt = DateTime.fromMillisecondsSinceEpoch(1614265330 * 1000);

bool standard({
  String timestamp = '1614265330',
  String signatures = signature,
  Duration shift = Duration.zero,
}) => verifyStandardWebhook(
  secret: secret,
  id: id,
  timestamp: timestamp,
  signatures: signatures,
  body: body,
  now: sentAt.add(shift),
);

void main() {
  test('accepts the example of Standard Webhooks', () {
    expect(standard(), isTrue);
    expect(standard(signatures: 'v1,bm90IGl0 $signature'), isTrue);
    expect(standard(signatures: 'v1,bm90IGl0'), isFalse);
  });

  test('reads the timestamps scribe read in pure Dart', () {
    expect(standard(timestamp: ' +01614265330 '), isTrue);
    expect(standard(timestamp: '0x603851F2'), isFalse);
    expect(standard(timestamp: '1614265330.0'), isFalse);
  });

  test('refuses a timestamp too old or too far ahead', () {
    expect(standard(shift: const Duration(seconds: 300)), isTrue);
    expect(standard(shift: const Duration(seconds: 301)), isFalse);
    expect(standard(shift: const Duration(seconds: -30)), isTrue);
    expect(standard(shift: const Duration(seconds: -31)), isFalse);
  });

  test('checks the hexadecimal HMAC scribe checked in pure Dart', () {
    const hex = '7d20c6bb624138f5b030b5e886eca8eec65e77c25b5bd1f7194302edccd3dd49';
    bool check(String presented) => verifyHmacWebhook(secret: 'clé', presented: presented, body: '{"é":1}');

    expect(check(hex), isTrue);
    expect(check('sha256=${hex.toUpperCase()}'), isTrue);
    expect(check('SHA256=$hex'), isFalse);
    expect(check('${hex}0'), isFalse);
    expect(check(''), isFalse);
  });
}
