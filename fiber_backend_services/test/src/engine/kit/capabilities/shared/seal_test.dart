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

final String sevens = 'k1:${base64.encode(List.filled(32, 7))}';
final String zeros = 'k1:${base64.encode(List.filled(32, 0))}';

void main() {
  group('ColumnCipher', () {
    test('decrypts what it encrypts, only for the same column', () {
      final cipher = ColumnCipher.parse(sevens);
      final stored = cipher.encrypt(value: '1 85 05', context: 'patients.id')!;
      expect(stored, startsWith('fiber1.k1.'));
      expect(
        cipher.decrypt(stored, 'patients.id'),
        isA<DecryptedColumn>().having((v) => v.value, 'value', '1 85 05'),
      );
      expect(cipher.decrypt(stored, 'patients.other'), isA<AlteredColumn>());
    });

    test('decrypts a value written before the kit', () {
      final value = ColumnCipher.parse(sevens).decrypt(
        'fiber1.k1.HQ2py2LWiN2rtzW-_jZc5xEvV2getsvfJB_eVDTYADfBPpnPELA=',
        'patients.national_id',
      );
      expect(
        value,
        isA<DecryptedColumn>().having((v) => v.value, 'value', '1 85 05 75'),
      );
    });

    test('tells a plain text from a value under an unknown key', () {
      final cipher = ColumnCipher.parse(sevens);
      final stored = cipher.encrypt(value: 'v', context: 't.c')!;
      expect(cipher.decrypt('plain', 't.c'), isA<NotEncryptedColumn>());
      expect(
        cipher.decrypt(stored.replaceFirst('k1', 'k9'), 't.c'),
        isA<UnknownColumnKey>().having((v) => v.id, 'id', 'k9'),
      );
    });

    test(
      'encrypts nothing without a key',
      () => expect(ColumnCipher.parse('').encrypt(value: 'v', context: 't.c'), isNull),
    );

    test(
      'refuses a key of the wrong length as a setting',
      () => expect(
        () => ColumnCipher.parse('k1:AAAA'),
        throwsA(
          isA<KitFailure>()
              .having((f) => f.kind, 'kind', KitFailureKind.setting)
              .having((f) => f.message, 'message', 'the key k1 of 32 bytes'),
        ),
      ),
    );
  });

  group('SearchIndexKey', () {
    test('gives the index scribe already stores', () {
      final key = SearchIndexKey.parse(base64.encode(List.filled(32, 9)))!;
      expect(
        key.index(value: 'ada@example.com', context: 'customers.email'),
        'aWCrCbzi5f8IMNGXf2-SYFFcZfTGBfzO9v-9TIS_RaQ',
      );
    });

    test('is absent for an empty spec', () => expect(SearchIndexKey.parse(' '), isNull));
  });

  group('JobCipher', () {
    test('opens a job sealed before the kit, only for its queue', () {
      final seal = JobCipher.parse(zeros);
      const sealed = 'k1.hr4seCSUzI9u8ZMBhLDujIXlnQCXTdvRM4Zu2iOnHFRCEEEKMt0=';
      expect(
        seal.unseal(sealed, 'sms'),
        isA<OpenedJob>().having((o) => o.text, 'text', '{"to":"x"}'),
      );
      expect(seal.unseal(sealed, 'mail'), isA<UnreadableJob>());
      expect(
        seal.unseal(sealed.replaceFirst('k1', 'k2'), 'sms'),
        isA<UnknownJobKey>(),
      );
    });

    test('keeps an ephemeral seal to this cipher', () {
      final sealed = JobCipher.ephemeral().seal(plain: 'x', purpose: 'sms');
      expect(JobCipher.ephemeral().unseal(sealed, 'sms'), isA<UnreadableJob>());
    });

    test('refuses an empty spec', () => expect(() => JobCipher.parse(''), throwsA(isA<KitFailure>())));
  });

  group(
    'SecretBox',
    () => test('opens a box sealed before the kit, only in its context', () {
      final box = SecretBox(secret: 'secret', purpose: 'totp v1');
      const sealed = 'EAash78WZStsPZ2P2nyGiGcr1N39i0V8R3b1orm64A==';
      expect(box.unseal(sealed: sealed, context: 'account:1'), utf8.encode('abc'));
      expect(box.unseal(sealed: sealed, context: 'account:2'), isNull);
      expect(
        box.unseal(
          sealed: box.seal(plain: [1, 2], context: 'a'),
          context: 'a',
        ),
        [1, 2],
      );
    }),
  );

  test(
    'deriveKey gives the key scribe already derives',
    () => expect(
      deriveKey(
        'secret',
        'access-token v1',
      ).map((byte) => byte.toRadixString(16).padLeft(2, '0')).join(),
      '3b751a35e7dd274f96e44d7cde6409a38218d595b842ea1ad542c3912db22bfe',
    ),
  );
}
