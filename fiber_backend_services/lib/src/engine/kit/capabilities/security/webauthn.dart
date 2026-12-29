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

import 'dart:typed_data';

import 'package:fiber_backend_services/src/engine/kit/call/call.dart';

/// The operations of `engine_kit::op` this file calls.
abstract final class _Op {
  /// `WEBAUTHN_RELYING_PARTY`.
  static const int relyingParty = 0x0401;

  /// `WEBAUTHN_CHALLENGE`.
  static const int challenge = 0x0402;

  /// `WEBAUTHN_AUTHENTICATOR_DATA`.
  static const int authenticatorData = 0x0403;

  /// `WEBAUTHN_ATTESTED_DATA`.
  static const int attestedData = 0x0404;

  /// `COSE_KEY_ALGORITHM`.
  static const int coseKeyAlgorithm = 0x0405;

  /// `COSE_VERIFY`.
  static const int coseVerify = 0x0406;
}

/// The checks WebAuthn asks of a relying party, for one site: the client
/// data a browser signs and the data of the authenticator.
///
/// A passkey resists phishing because the browser writes the origin of the
/// page into what the passkey signs, and the authenticator the hash of the
/// site it was made for: a page that imitates the site gets a signature
/// that names the wrong origin, which these checks refuse. The kit reads
/// every value, bounded before it is decoded, so that a passkey one
/// instance registers signs in on any other.
///
/// ```dart
/// final party = RelyingParty(rpId: 'example.com', origins: ['https://example.com']);
/// party.challengeOf(clientData: clientData, type: 'webauthn.get'); // the challenge, or null
/// party.authenticatorData(bytes)?.signCount;
/// ```
final class RelyingParty {
  /// The handle of the checks in the kit.
  final int _handle;

  /// The checks for the domain [rpId], such as `example.com`, whose pages
  /// are served from [origins], such as `https://example.com` or
  /// `android:apk-key-hash:...` for an app.
  RelyingParty({required String rpId, required Iterable<String> origins})
    : _handle = kitCall(
        op: _Op.relyingParty,
        write: (arguments) => arguments
          ..text(rpId)
          ..texts(origins),
      ).u64() {
    kitHandles.attach(this, _handle);
  }

  /// The challenge of [clientData], as the browser wrote it, when its
  /// `type` is [type], its origin one of this party's, and it is not sent
  /// from another origin; null otherwise, as for client data over 4096
  /// bytes or not a JSON object.
  String? challengeOf({required List<int> clientData, required String type}) => kitCall(
    op: _Op.challenge,
    write: (arguments) => arguments
      ..u64(_handle)
      ..bytes(clientData)
      ..text(type),
  ).optionalText();

  /// The data of the authenticator [bytes] hold, when they are made for
  /// this party's domain and say that the user was present and verified;
  /// null otherwise.
  ///
  /// When the data carries a new credential, its identifier must be 1 to
  /// 1023 bytes and its key an ES256 or RS256 COSE key the kit reads, or
  /// the data is refused.
  WebAuthnData? authenticatorData(List<int> bytes) {
    final reader = kitCall(
      op: _Op.authenticatorData,
      write: (arguments) => arguments
        ..u64(_handle)
        ..bytes(bytes),
    );
    if (!reader.boolean()) return null;
    final signCount = reader.u32();
    final flags = reader.u8();
    if (!reader.boolean()) return WebAuthnData(signCount: signCount, flags: flags);
    return WebAuthnData(
      signCount: signCount,
      flags: flags,
      credentialId: reader.bytes(),
      key: reader.bytes(),
      algorithm: reader.i64(),
    );
  }
}

/// What an authenticator says in the data it signs, as
/// [RelyingParty.authenticatorData] reads it.
final class WebAuthnData {
  /// How many times the passkey signed, or zero for a passkey that does
  /// not count, as most synced passkeys do not.
  final int signCount;

  /// The flags of the data, a byte, such as `0x10` for a passkey backed up.
  final int flags;

  /// The identifier of a new credential, or null outside a registration.
  final Uint8List? credentialId;

  /// The COSE bytes of the key of a new credential, as they are stored, or
  /// null outside a registration.
  final Uint8List? key;

  /// The COSE algorithm of [key], `-7` or `-257`, or null outside a
  /// registration.
  final int? algorithm;

  /// The data of [signCount] and [flags], with the credential, its key
  /// and its algorithm at registration.
  const WebAuthnData({
    required this.signCount,
    required this.flags,
    this.credentialId,
    this.key,
    this.algorithm,
  });
}

/// The authenticator data inside the attestation [attestationObject], a
/// CBOR map whose `fmt` is a text and whose `authData` is bytes, or null
/// when it is not one or is over 16384 bytes.
///
/// The statement of the attestation is not checked: which model of
/// authenticator made a passkey is not a question scribe answers.
///
/// ```dart
/// final data = webAuthnAttestedData(attestationObject);
/// if (data != null) party.authenticatorData(data);
/// ```
Uint8List? webAuthnAttestedData(List<int> attestationObject) {
  final reader = kitCall(
    op: _Op.attestedData,
    write: (arguments) => arguments.bytes(attestationObject),
  );
  return reader.boolean() ? reader.bytes() : null;
}

/// The COSE algorithm of the key [cose] holds, `-7` for ES256 or `-257`
/// for RS256, or null when it is neither an ES256 key on P-256 nor an
/// RS256 key of 2048 bits at least.
///
/// ```dart
/// coseKeyAlgorithm(storedKey); // -7
/// ```
int? coseKeyAlgorithm(List<int> cose) {
  final reader = kitCall(
    op: _Op.coseKeyAlgorithm,
    write: (arguments) => arguments.bytes(cose),
  );
  return reader.boolean() ? reader.i64() : null;
}

/// Whether [signature] is the signature of [message] by the key [cose]
/// holds, in the form WebAuthn sends it: DER for ES256, the raw block for
/// RS256. A key that does not read verifies nothing.
///
/// ```dart
/// verifyCoseSignature(cose: storedKey, message: [...authenticatorData, ...clientDataHash], signature: signature);
/// ```
bool verifyCoseSignature({
  required List<int> cose,
  required List<int> message,
  required List<int> signature,
}) => kitCall(
  op: _Op.coseVerify,
  write: (arguments) => arguments
    ..bytes(cose)
    ..bytes(message)
    ..bytes(signature),
).boolean();
