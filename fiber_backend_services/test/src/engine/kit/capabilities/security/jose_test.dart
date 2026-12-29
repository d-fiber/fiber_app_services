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

const String pem =
    r'-----BEGIN PRIVATE KEY-----\nMIGHAgEAMBMGByqGSM49AgEGCCqGSM49AwEHBG0wawIBAQQgyuTKc6tdqA9gbDU2\noJISshmvY95AydMu9agr3Nb5gJuhRANCAATyPeUfjVwTSCDcFUB6FhmwZudngnBH\nu2qgrB5GbG5ECQhjWGCzqVRyyDF9YUsTuvlqhqYHPOPb0yDxwwHQsZLB\n-----END PRIVATE KEY-----';

const String jwks =
    '{"keys": [{"kty": "EC", "crv": "P-256", "kid": "k1", '
    '"x": "8j3lH41cE0gg3BVAehYZsGbnZ4JwR7tqoKweRmxuRAk", '
    '"y": "CGNYYLOpVHLIMX1hSxO6-WqGpgc849vTIPHDAdCxksE"}]}';

const String nonce = 'a nonce of sixteen characters';

String part(Map<String, Object?> json) => base64Url.encode(utf8.encode(jsonEncode(json))).replaceAll('=', '');

String token(Map<String, Object?> claims) {
  final message = '${part({'alg': 'ES256', 'kid': 'k1'})}.${part(claims)}';
  final signature = Es256Signer.fromPem(pem).sign(utf8.encode(message));
  return '$message.${base64Url.encode(signature).replaceAll('=', '')}';
}

IdTokenVerdict verify({required String text, required ProviderKeys? keys}) => verifyIdToken(
  text,
  nonce: nonce,
  keys: keys,
  issuers: ['https://issuer.test'],
  audiences: ['app'],
  algorithms: ['ES256'],
  now: DateTime.fromMillisecondsSinceEpoch(1000 * 1000, isUtc: true),
  skew: const Duration(minutes: 1),
);

void main() {
  final claims = {
    'iss': 'https://issuer.test',
    'aud': 'app',
    'sub': 'person',
    'exp': 2000,
    'nonce': nonce,
  };

  test('Es256Signer signs as scribe signed in pure Dart', () {
    final signature = Es256Signer.fromPem(pem).sign(utf8.encode('hello'));
    expect(
      base64Url.encode(signature).replaceAll('=', ''),
      '0DhqXHOWAmOmZLa9BO_zaXtiXzlU8VE_EOv8AbPFiQ_yim1CASsTb5jnhl-xVoR9vkSAhOCuaQAiUZsuxYcITA',
    );
    expect(() => Es256Signer.fromPem('nope'), throwsA(isA<KitFailure>()));
  });

  test('verifyIdToken asks for the keys, then reads the identity', () {
    final text = token({
      ...claims,
      'email': 'ada@example.com',
      'email_verified': true,
    });
    expect(
      verify(text: text, keys: null),
      isA<UnknownIdTokenKey>().having((v) => v.keyId, 'keyId', 'k1'),
    );
    expect(
      verify(text: text, keys: ProviderKeys.parse(jwks)),
      isA<VerifiedIdToken>()
          .having((v) => v.subject, 'subject', 'person')
          .having((v) => v.clientId, 'clientId', 'app')
          .having((v) => v.email, 'email', 'ada@example.com')
          .having((v) => v.isEmailVerified, 'emailVerified', isTrue),
    );
  });

  test(
    'verifyIdToken refuses an expired token',
    () => expect(
      verify(text: token({...claims, 'exp': 900}), keys: ProviderKeys.parse(jwks)),
      isA<RefusedIdToken>(),
    ),
  );

  test('AccessTokenKeys signs the token scribe signed in pure Dart', () {
    final keys = AccessTokenKeys(current: 'secret');
    final claims = AccessTokenClaims(
      subject: 'acc1',
      role: 'user',
      session: 'ses1',
      expiresAt: DateTime.fromMillisecondsSinceEpoch(
        2000000000000,
        isUtc: true,
      ),
    );
    final text = keys.sign(claims);
    expect(
      text,
      'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCIsImtpZCI6IjUwMDY3NGI2MTVjYzJjNTgifQ.'
      'eyJzdWIiOiJhY2MxIiwicm9sZSI6InVzZXIiLCJzaWQiOiJzZXMxIiwiZXhwIjoyMDAwMDAwMDAwfQ.'
      'yCvJfxnf88l1KZOeLOtvcNAjCvU3SWi_2_Vo9zc_ihU',
    );
    expect(keys.verify(token: text, now: DateTime.utc(2030))?.session, 'ses1');
    expect(keys.verify(token: text, now: DateTime.utc(2040)), isNull);
    expect(
      AccessTokenKeys(
        current: 'next',
        previous: 'secret',
      ).verify(token: text, now: DateTime.utc(2030)),
      isNotNull,
    );
  });
}
