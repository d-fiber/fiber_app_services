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

const Map<String, String> maskedByScribeInDart = {
  'postgres://app:hunter2@db/x': 'postgres://[redacted]@db/x',
  'GET /x?token=abc&page=2': 'GET /x?token=[redacted]&page=2',
  'Authorization: Bearer abc.def': 'Authorization: [redacted]',
  'sent with Bearer abc.def, refused': 'sent with Bearer [redacted], refused',
  'protocols scribe, bearer.abc.def': 'protocols scribe, bearer [redacted]',
  'bad body {"password":"hunter2","name":"ada"}': 'bad body {"password":[redacted],"name":"ada"}',
  "{'token': 'a b c', 'page': 2}": "{'token': [redacted], 'page': 2}",
  'x-api-key: abc123': 'x-api-key: [redacted]',
  'password=a=b&page=2': 'password=[redacted]&page=2',
  'retry at 12:00, page=2': 'retry at 12:00, page=2',
  'see https://example.com/a@b': 'see https://example.com/a@b',
  '': '',
  'BASIC\u00a0abc xBearer abc Bearer \u00a0x bearer\tq\u2028r BeArEr .x':
      'BASIC\u00a0abc xBearer abc Bearer \u00a0x bearer [redacted]\u2028r BeArEr [redacted]',
  'Bearer x\ufeffy, basic a\u0085b': 'Bearer [redacted]\ufeffy, basic [redacted]',
  'bearerbasic x; basic..z; (basic) k': 'bearerbasic x; basic [redacted]; (basic) k',
  '\u212Aey=abc é token: "a\\"b" pwd=été;x': '\u212Aey=abc é token: [redacted] pwd=[redacted];x',
  'a://b://c:d@e f://@g h://x:y@': 'a://b://c:d@e f://@g h://[redacted]@',
  r'token = "unterminated \': 'token = [redacted]',
  'token: x]y}z, secret:\r\nnext': 'token: [redacted]}z, secret:\r\nnext',
  "auth='q' Author=me key : v": 'auth=[redacted] Author=me key : [redacted]',
  'été password=😀😀 fin': 'été password=[redacted] fin',
  '=:token=:x': '=:token=[redacted]',
};

void main() {
  test('masks texts as scribe masked them in pure Dart', () {
    for (final MapEntry(key: text, value: masked) in maskedByScribeInDart.entries) {
      expect(redactText(text), masked, reason: text);
    }
  });

  test('judges keys as scribe judged them in pure Dart', () {
    for (final key in ['\u212Aey', 'API_KEY', 'Pass-Word', 'pin', 'PIN']) {
      expect(isSensitiveKey(key), isTrue, reason: key);
    }
    for (final key in ['monkey', 'spin', 'İd', 'author', 'cache_key_count']) {
      expect(isSensitiveKey(key), isFalse, reason: key);
    }
  });

  test('replaces a masked value with the mask it exports', () {
    expect(redactText('pwd=x'), 'pwd=$redactionMask');
  });
}
