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
import 'package:fiber_backend_services/src/engine/kit/call/codec.dart';

/// The operations of `engine_kit::op` this file calls.
abstract final class _Op {
  /// `KEY_SET`.
  static const int keySet = 0x0301;

  /// `ID_TOKEN_VERIFY`.
  static const int idTokenVerify = 0x0302;

  /// `ES256_SIGNER`.
  static const int es256Signer = 0x0303;

  /// `ES256_SIGN`.
  static const int es256Sign = 0x0304;

  /// `ACCESS_KEYS`.
  static const int accessKeys = 0x0305;

  /// `ACCESS_SIGN`.
  static const int accessSign = 0x0306;

  /// `ACCESS_VERIFY`.
  static const int accessVerify = 0x0307;

  /// `PROVIDER_PROFILE`.
  static const int providerProfile = 0x0308;

  /// `KEY_CACHE_INITIALIZE`.
  static const int keyCacheInitialize = 0x0309;

  /// `KEY_CACHE_VERIFY`.
  static const int keyCacheVerify = 0x030A;

  /// `KEY_CACHE_REFRESH`.
  static const int keyCacheRefresh = 0x030B;

  /// `KEY_CACHE_SETTLE`.
  static const int keyCacheSettle = 0x030C;

  /// `APPLE_CLIENT_SECRET`.
  static const int appleClientSecret = 0x030D;

  /// `APPLE_GRANT_SUBJECT`.
  static const int appleGrantSubject = 0x030E;

  /// `OPENID_VARIABLES`.
  static const int openIdVariables = 0x030F;

  /// `OPENID_ISSUER_ACCEPTABLE`.
  static const int openIdIssuerAcceptable = 0x0310;
}

/// The signing keys a provider publishes, read from its JSON Web Key Set.
///
/// The host fetches the set and decides how long to keep it; the kit reads
/// it once, keeping only the signing keys it can use: an RSA key of 2048
/// bits or more, an EC point on P-256, each for its own algorithm.
///
/// ```dart
/// final keys = ProviderKeys.parse(await fetchJwks());
/// verifyIdToken(token, nonce: nonce, keys: keys, ...);
/// ```
final class ProviderKeys {
  /// The handle of the keys in the kit.
  final int _handle;

  /// The keys the key set [json] lists; a document of another shape gives
  /// no key.
  factory ProviderKeys.parse(String json) => ProviderKeys._(
    kitCall(op: _Op.keySet, write: (arguments) => arguments.text(json)).u64(),
  );

  /// The keys of [_handle].
  ProviderKeys._(this._handle) {
    kitHandles.attach(this, _handle);
  }
}

/// What [verifyIdToken] found in an identity token.
sealed class IdTokenVerdict {
  /// A verdict.
  const IdTokenVerdict();
}

/// A token that proves the identity it names.
final class VerifiedIdToken extends IdTokenVerdict {
  /// The identifier of the person at the provider, 1 to 255 characters.
  final String subject;

  /// The client identifier of the project the token was issued for.
  final String clientId;

  /// The address the provider gives, or null.
  final String? email;

  /// Whether the provider says it verified [email].
  final bool isEmailVerified;

  /// The verdict of a token naming [subject], issued for [clientId].
  const VerifiedIdToken({
    required this.subject,
    required this.clientId,
    required this.email,
    required this.isEmailVerified,
  });
}

/// A token that proves nothing; the reason is not given.
final class RefusedIdToken extends IdTokenVerdict {
  /// The verdict.
  const RefusedIdToken();
}

/// A token signed by a key the given keys do not hold: the host fetches the
/// keys again, within its own bounds, and verifies once more.
final class UnknownIdTokenKey extends IdTokenVerdict {
  /// The identifier of the key the token names.
  final String keyId;

  /// The verdict of a token naming the key [keyId].
  const UnknownIdTokenKey(this.keyId);
}

/// What the identity token [token], given with the [nonce] of its sign-in,
/// proves, its signature checked with [keys].
///
/// A token is verified when a key of [keys] signed it with one of
/// [algorithms] that the key is made for, its issuer is one of [issuers],
/// its audience one of [audiences], its `nonce` claim the nonce or its
/// SHA-256 in hexadecimal, and it has not expired at [now], allowing
/// [skew] between the clocks. Without [keys], a token whose header passes
/// is answered [UnknownIdTokenKey], so that the keys are fetched only for a
/// token worth checking.
///
/// ```dart
/// final verdict = verifyIdToken(
///   token,
///   nonce: nonce,
///   keys: keys,
///   issuers: ['https://accounts.google.com'],
///   audiences: ['1234.apps.googleusercontent.com'],
///   algorithms: ['RS256'],
///   now: DateTime.now(),
///   skew: const Duration(minutes: 1),
/// );
/// ```
IdTokenVerdict verifyIdToken(
  String token, {
  required String nonce,
  required ProviderKeys? keys,
  required Iterable<String> issuers,
  required Iterable<String> audiences,
  required Iterable<String> algorithms,
  required DateTime now,
  required Duration skew,
}) {
  final reader = kitCall(
    op: _Op.idTokenVerify,
    write: (arguments) => arguments
      ..u64(keys?._handle ?? 0)
      ..text(token)
      ..text(nonce)
      ..texts(issuers)
      ..texts(audiences)
      ..texts(algorithms)
      ..i64(now.millisecondsSinceEpoch ~/ 1000)
      ..i64(skew.inSeconds),
  );
  return _readVerdict(reader);
}

/// The verdict on a token, as `ID_TOKEN_VERIFY` and `KEY_CACHE_VERIFY`
/// answer it.
IdTokenVerdict _readVerdict(KitReader reader) => switch (reader.u8()) {
  0 => VerifiedIdToken(
    subject: reader.text(),
    clientId: reader.text(),
    email: reader.optionalText(),
    isEmailVerified: reader.boolean(),
  ),
  2 => UnknownIdTokenKey(reader.text()),
  _ => const RefusedIdToken(),
};

/// A private key on P-256 that signs ES256, deterministically (RFC 6979),
/// as the client secret of Apple asks.
///
/// ```dart
/// final key = Es256Signer.fromPem(pem);
/// final signature = key.sign(utf8.encode('$header.$claims')); // 64 bytes
/// ```
final class Es256Signer {
  /// The handle of the key in the kit.
  final int _handle;

  /// The key in [pem], an unencrypted PKCS #8 key on P-256, with or without
  /// its `BEGIN PRIVATE KEY` lines, its line breaks real or written `\n`.
  ///
  /// Throws a [KitFailure] of kind setting, quoting nothing of the key,
  /// when [pem] is not such a key.
  factory Es256Signer.fromPem(String pem) => Es256Signer._(
    kitCall(op: _Op.es256Signer, write: (arguments) => arguments.text(pem)).u64(),
  );

  /// The key of [_handle].
  Es256Signer._(this._handle) {
    kitHandles.attach(this, _handle);
  }

  /// The signature of [message], `r` then `s`, 32 bytes each.
  Uint8List sign(List<int> message) => kitCall(
    op: _Op.es256Sign,
    write: (arguments) => arguments
      ..u64(_handle)
      ..bytes(message),
  ).bytes();
}

/// What an access token says.
final class AccessTokenClaims {
  /// The account the token speaks for.
  final String subject;

  /// The role of that account when the token was issued.
  final String role;

  /// The session the token belongs to.
  final String session;

  /// When the token stops being accepted, to the second, in UTC.
  final DateTime expiresAt;

  /// The claims of a token for [subject] of [role], through [session],
  /// valid until [expiresAt].
  const AccessTokenClaims({
    required this.subject,
    required this.role,
    required this.session,
    required this.expiresAt,
  });
}

/// The keys of the access tokens, JSON Web Tokens signed with HMAC-SHA256
/// under a key derived from the token secret.
///
/// The current secret signs and the previous one, kept while it rotates
/// out, still checks. A token whose header is not exactly the one of these
/// keys is refused before its signature is looked at.
///
/// ```dart
/// final keys = AccessTokenKeys(current: tokenSecret);
/// final token = keys.sign(claims);
/// keys.verify(token, now: DateTime.now())?.subject;
/// ```
final class AccessTokenKeys {
  /// The handle of the keys in the kit.
  final int _handle;

  /// The keys of [current], and of [previous] when a secret rotates out.
  AccessTokenKeys({required String current, String? previous})
    : _handle = kitCall(
        op: _Op.accessKeys,
        write: (arguments) => arguments
          ..text(current)
          ..optionalText(previous),
      ).u64() {
    kitHandles.attach(this, _handle);
  }

  /// The token of [claims], signed with the current key.
  String sign(AccessTokenClaims claims) => kitCall(
    op: _Op.accessSign,
    write: (arguments) => arguments
      ..u64(_handle)
      ..text(claims.subject)
      ..text(claims.role)
      ..text(claims.session)
      ..i64(claims.expiresAt.millisecondsSinceEpoch ~/ 1000),
  ).text();

  /// The claims of [token] when one of these keys signed it and it has not
  /// expired at [now]; null otherwise, whatever the reason.
  AccessTokenClaims? verify({required String token, required DateTime now}) {
    final reader = kitCall(
      op: _Op.accessVerify,
      write: (arguments) => arguments
        ..u64(_handle)
        ..text(token)
        ..i64(now.millisecondsSinceEpoch ~/ 1000),
    );
    if (!reader.boolean()) return null;
    return AccessTokenClaims(
      subject: reader.text(),
      role: reader.text(),
      session: reader.text(),
      expiresAt: DateTime.fromMillisecondsSinceEpoch(
        reader.i64() * 1000,
        isUtc: true,
      ),
    );
  }
}

/// Who signs the identity tokens of a provider, and how: Google, Apple, or
/// an OpenID Connect provider a role names.
///
/// The kit fixes Google and Apple; an OpenID Connect provider comes from
/// the issuer the environment gives, its keys named by the discovery
/// document under that issuer.
///
/// ```dart
/// final keycloak = ProviderProfile.openId('keycloak', issuer: 'https://sso.example.com/realms/staff');
/// keycloak.name; // openid:keycloak
/// keycloak.discovery; // https://sso.example.com/realms/staff/.well-known/openid-configuration
/// ```
final class ProviderProfile {
  /// The name stored with the credential: `google`, `apple`, or `openid:`
  /// then the name the role gave.
  final String name;

  /// Where the provider publishes its keys, or null when its discovery
  /// document names it.
  final String? keys;

  /// The discovery document that names the keys and the algorithms, or
  /// null for a provider whose keys are fixed.
  final String? discovery;

  /// The issuers a token of this provider names.
  final List<String> issuers;

  /// The algorithms its tokens may be signed with.
  final List<String> algorithms;

  /// The provider [name], whose tokens name one of [issuers] and are signed
  /// with one of [algorithms] by the keys at [keys], or by the keys its
  /// [discovery] document names.
  const ProviderProfile({
    required this.name,
    required this.keys,
    required this.discovery,
    required this.issuers,
    required this.algorithms,
  });

  /// Google: its keys at `www.googleapis.com`, RS256.
  factory ProviderProfile.google() => ProviderProfile._read((arguments) => arguments.u8(0));

  /// Apple: its keys at `appleid.apple.com`, RS256.
  factory ProviderProfile.apple() => ProviderProfile._read((arguments) => arguments.u8(1));

  /// The OpenID Connect provider a role names [name], whose tokens name
  /// [issuer] exactly as the environment writes it, signed with RS256 or
  /// ES256.
  factory ProviderProfile.openId({required String name, required String issuer}) => ProviderProfile._read(
    (arguments) => arguments
      ..u8(2)
      ..text(name)
      ..text(issuer),
  );

  /// The profile `PROVIDER_PROFILE` answers for the provider [write] names.
  factory ProviderProfile._read(void Function(KitWriter arguments) write) {
    final reader = kitCall(op: _Op.providerProfile, write: write);
    return ProviderProfile(
      name: reader.text(),
      keys: reader.optionalText(),
      discovery: reader.optionalText(),
      issuers: reader.texts(),
      algorithms: reader.texts(),
    );
  }
}

/// What a host does next for the keys of a [KeyCache].
sealed class KeyStep {
  /// A step.
  const KeyStep();
}

/// Wait for the fetch in progress and take what it gives, the keys or its
/// failure.
final class KeyJoinStep extends KeyStep {
  /// The step.
  const KeyJoinStep();
}

/// Nothing: the keys were fetched less than a minute ago, and the token
/// proves nothing.
final class KeySkipStep extends KeyStep {
  /// The step.
  const KeySkipStep();
}

/// Fail as a provider out of reach with [message]: a fetch failed less
/// than a minute ago, or the discovery document cannot be used.
final class KeyUnavailableStep extends KeyStep {
  /// The message of the failure.
  final String message;

  /// Why the discovery document cannot be used, or null when the step
  /// comes from a failed fetch.
  final String? reason;

  /// The step failing with [message], after [reason] is written to the
  /// journal when the discovery document was refused.
  const KeyUnavailableStep({required this.message, this.reason});
}

/// Fetch [uri] with a GET, then hand the answer to [KeyCache.settle].
final class KeyFetchStep extends KeyStep {
  /// The address to fetch.
  final String uri;

  /// What it is: `keys` or `discovery document`.
  final String what;

  /// The step fetching [uri], [what] naming it in a failure.
  const KeyFetchStep({required this.uri, required this.what});
}

/// Throw the failure of the fetch.
final class KeyRethrowStep extends KeyStep {
  /// The step.
  const KeyRethrowStep();
}

/// The keys are fetched and kept: check the token again with them.
final class KeyReadyStep extends KeyStep {
  /// The step.
  const KeyReadyStep();
}

/// The keys of one provider, the time they hold, and the fetches of them.
///
/// The host only fetches over HTTP; the kit decides when and what. The
/// keys are kept for the `max-age` of their `Cache-Control`, between a
/// minute and a day, an hour without one, and fetched again when a token
/// names a key not seen yet, at most once a minute; calls at the same
/// moment share one fetch.
///
/// ```dart
/// final cache = KeyCache(ProviderProfile.google());
/// var verdict = cache.verify(token, nonce: nonce, audiences: clients, now: now, skew: skew);
/// if (verdict is UnknownIdTokenKey && cache.refresh(now) case KeyFetchStep(:final uri)) {
///   final response = await get(uri);
///   cache.settle(body: response.bytes, cacheControl: response.headers['cache-control']);
///   verdict = cache.verify(token, nonce: nonce, audiences: clients, now: now, skew: skew, isFresh: true);
/// }
/// ```
final class KeyCache {
  /// The handle of the cache in the kit.
  final int _handle;

  /// The cache of the provider [profile], holding no key yet.
  ///
  /// Throws a [KitFailure] when [profile] names neither keys nor a
  /// discovery document.
  KeyCache(ProviderProfile profile)
    : _handle = kitCall(
        op: _Op.keyCacheInitialize,
        write: (arguments) => arguments
          ..text(profile.name)
          ..optionalText(profile.keys)
          ..optionalText(profile.discovery)
          ..texts(profile.issuers)
          ..texts(profile.algorithms),
      ).u64() {
    kitHandles.attach(this, _handle);
  }

  /// What [token] proves for the sign-in of [nonce], for a project whose
  /// client identifiers are [audiences], at [now] with [skew] of
  /// difference allowed between the clocks.
  ///
  /// The token is checked with the keys while they hold at [now], or, when
  /// [isFresh], with the keys the fetch just waited for brought.
  IdTokenVerdict verify({
    required String token,
    required String nonce,
    required Iterable<String> audiences,
    required DateTime now,
    required Duration skew,
    bool isFresh = false,
  }) => _readVerdict(
    kitCall(
      op: _Op.keyCacheVerify,
      write: (arguments) => arguments
        ..u64(_handle)
        ..text(token)
        ..text(nonce)
        ..texts(audiences)
        ..i64(now.microsecondsSinceEpoch)
        ..i64(skew.inSeconds)
        ..u8(isFresh ? 1 : 0),
    ),
  );

  /// What the host does at [now] to have keys a token names and the cache
  /// does not hold: a [KeyJoinStep], a [KeySkipStep], a
  /// [KeyUnavailableStep] or a [KeyFetchStep].
  KeyStep refresh(DateTime now) {
    final reader = kitCall(
      op: _Op.keyCacheRefresh,
      write: (arguments) => arguments
        ..u64(_handle)
        ..i64(now.microsecondsSinceEpoch),
    );
    return switch (reader.u8()) {
      0 => const KeyJoinStep(),
      1 => const KeySkipStep(),
      2 => KeyUnavailableStep(message: reader.text()),
      _ => KeyFetchStep(uri: reader.text(), what: reader.text()),
    };
  }

  /// What the host does once the fetch it was asked for answered [body]
  /// with [cacheControl], or failed when [body] is null: a
  /// [KeyRethrowStep], a [KeyReadyStep], a [KeyUnavailableStep] with its
  /// reason, or a [KeyFetchStep].
  KeyStep settle({required List<int>? body, String? cacheControl}) {
    final reader = kitCall(
      op: _Op.keyCacheSettle,
      write: (arguments) {
        arguments.u64(_handle);
        if (body == null) {
          arguments.u8(0);
        } else {
          arguments
            ..u8(1)
            ..bytes(body)
            ..optionalText(cacheControl);
        }
      },
    );
    return switch (reader.u8()) {
      0 => const KeyRethrowStep(),
      1 => const KeyReadyStep(),
      2 => KeyUnavailableStep(message: reader.text(), reason: reader.text()),
      _ => KeyFetchStep(uri: reader.text(), what: reader.text()),
    };
  }
}

/// The client secret of the calls a server makes to Apple for [clientId]:
/// a token signed with ES256 by [signer], the key named [keyId] at Apple
/// of the team [teamId], issued at [now] and valid five minutes.
///
/// ```dart
/// final secret = appleClientSecret(signer: signer, teamId: 'TEAM123456', keyId: 'KEY1234567', clientId: 'com.example.app', now: now);
/// ```
String appleClientSecret({
  required Es256Signer signer,
  required String teamId,
  required String keyId,
  required String clientId,
  required DateTime now,
}) => kitCall(
  op: _Op.appleClientSecret,
  write: (arguments) => arguments
    ..u64(signer._handle)
    ..text(teamId)
    ..text(keyId)
    ..text(clientId)
    ..i64(now.millisecondsSinceEpoch ~/ 1000),
).text();

/// The `sub` of the identity token [idToken] Apple's token endpoint
/// returned, or null when the token was not issued to [clientId].
///
/// The signature is not checked: the token arrives straight from Apple
/// over TLS, in the answer to a call the server made.
String? appleGrantSubject({required String idToken, required String clientId}) => kitCall(
  op: _Op.appleGrantSubject,
  write: (arguments) => arguments
    ..text(idToken)
    ..text(clientId),
).optionalText();

/// The variables that set the OpenID Connect provider a role names.
final class OpenIdVariables {
  /// The variable of the issuer.
  final String issuer;

  /// The variable of the client identifiers.
  final String clientIds;

  /// The variables [issuer] and [clientIds].
  const OpenIdVariables({required this.issuer, required this.clientIds});

  /// The variables of the provider a role names [name]:
  /// `OPENID_<NAME>_ISSUER` and `OPENID_<NAME>_CLIENT_IDS`, the name in
  /// upper case and its hyphens written `_`.
  ///
  /// ```dart
  /// OpenIdVariables.of('azure-ad').issuer; // OPENID_AZURE_AD_ISSUER
  /// ```
  factory OpenIdVariables.of(String name) {
    final reader = kitCall(op: _Op.openIdVariables, write: (arguments) => arguments.text(name));
    return OpenIdVariables(issuer: reader.text(), clientIds: reader.text());
  }
}

/// Whether [issuer] can be the issuer of an OpenID Connect provider: an
/// https address, or http on this machine, with a host and without query
/// or fragment.
bool isAcceptableOpenIdIssuer(String issuer) =>
    kitCall(op: _Op.openIdIssuerAcceptable, write: (arguments) => arguments.text(issuer)).boolean();
