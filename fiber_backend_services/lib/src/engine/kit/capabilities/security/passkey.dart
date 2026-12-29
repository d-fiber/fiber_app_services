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

import 'package:fiber_backend_services/src/engine/kit/call/call.dart';
import 'package:fiber_backend_services/src/engine/kit/call/codec.dart';

/// The operations of `engine_kit::op` this file calls.
abstract final class _Op {
  /// `PASSKEY_SIGN_IN_OPTIONS`.
  static const int signInOptions = 0x2A01;

  /// `PASSKEY_CREATION_OPTIONS`.
  static const int creationOptions = 0x2A02;

  /// `PASSKEY_REGISTRATION_OPEN`.
  static const int registrationOpen = 0x2A03;

  /// `PASSKEY_REGISTRATION_CHECK`.
  static const int registrationCheck = 0x2A04;

  /// `PASSKEY_DOMAIN`.
  static const int domain = 0x2A05;

  /// `PASSKEY_ORIGINS`.
  static const int origins = 0x2A06;
}

/// The domain of the passkeys of a project and the origins of its pages.
///
/// ```dart
/// const domain = PasskeyDomain(rpId: 'example.com', origins: ['https://example.com']);
/// ```
final class PasskeyDomain {
  /// The domain the passkeys are made for.
  final String rpId;

  /// The origins whose pages may use the passkeys.
  final List<String> origins;

  /// The domain [rpId], such as `example.com`, whose pages are served from
  /// [origins], such as `https://example.com` or
  /// `android:apk-key-hash:...` for an app.
  const PasskeyDomain({required this.rpId, required this.origins});

  /// Writes the domain and its origins, as the kit reads them.
  void _write(KitWriter arguments) => arguments
    ..text(rpId)
    ..texts(origins);
}

/// The `publicKey` options of a sign-in by passkey for [challenge] on
/// [rpId], as JSON: no credential is listed, so the platform offers every
/// passkey it holds for the domain, and the user must be verified.
///
/// ```dart
/// final options = jsonDecode(passkeySignInOptions(challenge: challenge, rpId: 'example.com'));
/// ```
String passkeySignInOptions({required String challenge, required String rpId}) => kitCall(
  op: _Op.signInOptions,
  write: (arguments) => arguments
    ..text(challenge)
    ..text(rpId),
).text();

/// The `publicKey` options of a new passkey for [challenge] on [rpId],
/// whose project is named [rpName], for the account [account], as JSON.
///
/// The passkey is shown under [email], else [phone], else [account]; it
/// must be discoverable and verify its user, ES256 and RS256 are offered,
/// and the credentials [excluded] are not made again on the same
/// authenticator.
///
/// ```dart
/// final options = passkeyCreationOptions(
///   challenge: challenge,
///   rpId: 'example.com',
///   rpName: 'Example',
///   account: accountId,
///   email: 'ada@example.com',
///   phone: null,
///   excluded: const [],
/// );
/// ```
String passkeyCreationOptions({
  required String challenge,
  required String rpId,
  required String rpName,
  required String account,
  required String? email,
  required String? phone,
  required List<String> excluded,
}) => kitCall(
  op: _Op.creationOptions,
  write: (arguments) => arguments
    ..text(challenge)
    ..text(rpId)
    ..text(rpName)
    ..text(account)
    ..optionalText(email)
    ..optionalText(phone)
    ..texts(excluded),
).text();

/// Where the registration of a passkey stands before its challenge is
/// spent.
enum PasskeyOpening {
  /// The name is empty or over 64 UTF-16 units.
  invalidName,

  /// The credential signs no challenge of a creation from an origin of the
  /// domain, or does not read.
  unsigned,

  /// The credential signs a challenge, to spend before
  /// [passkeyRegistrationCheck].
  signed,

  /// The project serves no passkey.
  unserved,
}

/// The opening of the registration of a passkey, as
/// [checkPasskeyRegistration] judged it.
final class PasskeyOpened {
  /// Where the registration stands.
  final PasskeyOpening opening;

  /// The challenge to spend, when [opening] is [PasskeyOpening.signed].
  final String? challenge;

  /// The opening [opening], with the [challenge] the credential signs.
  const PasskeyOpened({required this.opening, this.challenge});
}

/// Opens the registration of [credential], the JSON of
/// `PublicKeyCredential.toJSON()`, named [name], on [domain], or on none
/// when the project serves no passkey.
///
/// The name is judged first, then whether passkeys are served, then the
/// client data, which must be a creation from one of the origins.
///
/// ```dart
/// final opened = checkPasskeyRegistration(credential, domain: domain, name: 'Phone');
/// if (opened.opening == PasskeyOpening.signed) await spend(opened.challenge!);
/// ```
PasskeyOpened checkPasskeyRegistration(String credential, {required PasskeyDomain? domain, required String? name}) {
  final reader = kitCall(
    op: _Op.registrationOpen,
    write: (arguments) {
      _optionalDomain(arguments: arguments, domain: domain);
      arguments
        ..text(credential)
        ..optionalText(name);
    },
  );
  return switch (reader.u8()) {
    0 => const PasskeyOpened(opening: PasskeyOpening.invalidName),
    1 => const PasskeyOpened(opening: PasskeyOpening.unsigned),
    2 => PasskeyOpened(opening: PasskeyOpening.signed, challenge: reader.text()),
    _ => const PasskeyOpened(opening: PasskeyOpening.unserved),
  };
}

/// A new passkey, as [passkeyRegistrationCheck] read it.
final class NewPasskey {
  /// The identifier its authenticator chose, in base64url.
  final String credentialId;

  /// Its COSE key, in base64url, as it is stored.
  final String publicKey;

  /// The COSE algorithm of its key, `-7` for ES256 or `-257` for RS256.
  final int algorithm;

  /// How many times it signed, or zero for a passkey that does not count.
  final int signCount;

  /// Whether it is backed up to the cloud of its maker.
  final bool isBackedUp;

  /// The passkey of [credentialId].
  const NewPasskey({
    required this.credentialId,
    required this.publicKey,
    required this.algorithm,
    required this.signCount,
    required this.isBackedUp,
  });
}

/// The passkey [credential] carries for [account], once the challenge it
/// signs was spent for [tokenAccount], or null when it was not spent.
///
/// The passkey is refused, null, unless the challenge was issued to
/// [account], the attestation holds authenticator data made for the
/// domain, with the user present and verified, and its credential is the
/// one the JSON names, with an ES256 or RS256 key.
///
/// ```dart
/// final passkey = passkeyRegistrationCheck(credential, domain: domain, tokenAccount: spent, account: accountId);
/// ```
NewPasskey? passkeyRegistrationCheck(
  String credential, {
  required PasskeyDomain domain,
  required String? tokenAccount,
  required String account,
}) {
  final reader = kitCall(
    op: _Op.registrationCheck,
    write: (arguments) {
      domain._write(arguments);
      arguments
        ..text(credential)
        ..optionalText(tokenAccount)
        ..text(account);
    },
  );
  if (reader.u8() == 0) return null;
  return NewPasskey(
    credentialId: reader.text(),
    publicKey: reader.text(),
    algorithm: reader.i64(),
    signCount: reader.u32(),
    isBackedUp: reader.boolean(),
  );
}

/// How the domain of the passkeys of a project reads.
enum PasskeyRpId {
  /// None: the project serves no passkey.
  none,

  /// A host name, such as `example.com`.
  hostName,

  /// Not a host name.
  invalid,
}

/// How [rpId], trimmed and in lower case, reads as the domain of the
/// passkeys of a project.
///
/// ```dart
/// passkeyRpId('example.com'); // PasskeyRpId.hostName
/// ```
PasskeyRpId passkeyRpId(String? rpId) =>
    PasskeyRpId.values[kitCall(op: _Op.domain, write: (arguments) => arguments.optionalText(rpId)).u8()];

/// An origin of the pages of a project, with the scheme and the host its
/// URI names, empty when it names none.
final class PasskeyOrigin {
  /// The origin, such as `https://example.com`.
  final String origin;

  /// Its scheme, such as `https`.
  final String scheme;

  /// Its host, such as `example.com`.
  final String host;

  /// The origin [origin], of [scheme] and [host].
  const PasskeyOrigin({required this.origin, required this.scheme, required this.host});
}

/// Whether every one of [origins] may use the passkeys of [rpId]: on the
/// domain or under it and over https, or over http on this machine, or an
/// app of Android.
///
/// ```dart
/// passkeyOriginsHold(rpId: 'example.com', origins: [PasskeyOrigin(origin: 'https://example.com', scheme: 'https', host: 'example.com')]); // true
/// ```
bool passkeyOriginsHold({required String rpId, required List<PasskeyOrigin> origins}) => kitCall(
  op: _Op.origins,
  write: (arguments) => arguments
    ..text(rpId)
    ..texts(origins.map((origin) => origin.origin).toList())
    ..texts(origins.map((origin) => origin.scheme).toList())
    ..texts(origins.map((origin) => origin.host).toList()),
).boolean();

/// Writes [domain], or its absence, as the kit reads it.
void _optionalDomain({required KitWriter arguments, required PasskeyDomain? domain}) {
  if (domain == null) {
    arguments.u8(0);
  } else {
    arguments.u8(1);
    domain._write(arguments);
  }
}
