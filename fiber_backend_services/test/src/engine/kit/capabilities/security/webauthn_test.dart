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

const String attestation =
    'o2NmbXRkbm9uZWdhdHRTdG10oGhhdXRoRGF0YViUKAWYKbEFHwTvAxGQZ8DOCeBSd2EokPjgh08djs4a4DRdAAAAAwAAAAAAAAAAAAAAAAAAAAAAEAECAwQFBgcICQoLDA0ODxClAQIDJiABIVggYP7UuiVanTHJYet0xjVtaMBJuJI7Yfps5mliLmDyn7YiWCB5A_4QCLi8maQa6elWKLxk8vGyDC1-n1F3o8KU1EYimQ';

const String coseKey =
    'pQECAyYgASFYIGD-1LolWp0xyWHrdMY1bWjASbiSO2H6bOZpYi5g8p-2IlggeQP-EAi4vJmkGunpVii8ZPLxsgwtfp9Rd6PClNRGIpk';

const String signInData = 'KAWYKbEFHwTvAxGQZ8DOCeBSd2EokPjgh08djs4a4DQFAAAABw';

const String clientData =
    'eyJ0eXBlIjoid2ViYXV0aG4uZ2V0IiwiY2hhbGxlbmdlIjoiWTJoaGJHeGxibWRsIiwib3JpZ2luIjoiaHR0cHM6Ly9hcHAuZXhhbXBsZS5jb20ifQ';

const String signed = 'KAWYKbEFHwTvAxGQZ8DOCeBSd2EokPjgh08djs4a4DQFAAAAB42-qfGiqVGX1kxcI_jKG13Sxx_X173-DAdf_jILA97W';

const String signature =
    'MEUCIEODYkJ0eV6ISl2W1UQc3Cc-zwpa11pRRlvuUeya6jQTAiEAgoXgS5kvyIV9pFuuTnnzYC1y4tGAEpSTgVVczidpDis';

List<int> bytes(String text) => base64Url.decode(base64Url.normalize(text));

final party = RelyingParty(
  rpId: 'app.example.com',
  origins: ['https://app.example.com'],
);

void main() {
  test('reads the registration scribe read in Dart', () {
    final data = party.authenticatorData(
      webAuthnAttestedData(bytes(attestation))!,
    )!;
    expect(data.signCount, 3);
    expect(data.flags, 93);
    expect(data.credentialId, List.generate(16, (index) => index + 1));
    expect(data.key, bytes(coseKey));
    expect(data.algorithm, -7);
    expect(webAuthnAttestedData(const [0xa0]), isNull);
  });

  test('reads a sign-in, and refuses the data of another site', () {
    final data = party.authenticatorData(bytes(signInData))!;
    expect(data.signCount, 7);
    expect(data.flags, 5);
    expect(data.credentialId, isNull);
    expect(
      RelyingParty(
        rpId: 'evil.example.com',
        origins: const [],
      ).authenticatorData(bytes(signInData)),
      isNull,
    );
  });

  test('reads the challenge of client data of one of its origins', () {
    expect(
      party.challengeOf(clientData: bytes(clientData), type: 'webauthn.get'),
      'Y2hhbGxlbmdl',
    );
    expect(party.challengeOf(clientData: bytes(clientData), type: 'webauthn.create'), isNull);
    expect(party.challengeOf(clientData: utf8.encode('not json'), type: 'webauthn.get'), isNull);
  });

  test('checks the signature of a passkey scribe checked in Dart', () {
    expect(coseKeyAlgorithm(bytes(coseKey)), -7);
    expect(coseKeyAlgorithm(const [0xa0]), isNull);
    expect(
      verifyCoseSignature(cose: bytes(coseKey), message: bytes(signed), signature: bytes(signature)),
      isTrue,
    );
    expect(
      verifyCoseSignature(
        cose: bytes(coseKey),
        message: [
          ...bytes(signed),
          0,
        ],
        signature: bytes(signature),
      ),
      isFalse,
    );
    expect(verifyCoseSignature(cose: const [0xa0], message: const [], signature: const []), isFalse);
  });
}
