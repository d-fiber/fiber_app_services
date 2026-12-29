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

import 'package:fiber_backend_services/src/auth/auth_client.dart';
import 'package:fiber_backend_services/src/auth/auth_settings.dart';
import 'package:fiber_backend_services/src/auth/credential/mfa/factors.dart';
import 'package:fiber_backend_services/src/auth/credential/passkey/passkey_store.dart';
import 'package:fiber_backend_services/src/auth/credential/password/breached_passwords.dart';
import 'package:fiber_backend_services/src/auth/credential/password/password_hasher.dart';
import 'package:fiber_backend_services/src/auth/credential/provider/apple/apple_tokens.dart';
import 'package:fiber_backend_services/src/auth/credential/provider/identity_provider.dart';
import 'package:fiber_backend_services/src/auth/credential/provider/verification/id_token_verifier.dart';
import 'package:fiber_backend_services/src/auth/device/devices.dart';
import 'package:fiber_backend_services/src/auth/message/auth_messages.dart';
import 'package:fiber_backend_services/src/auth/session/sessions.dart';
import 'package:fiber_backend_services/src/auth/session/token/session_keys.dart';
import 'package:fiber_backend_services/src/auth/token/one_time_tokens.dart';
import 'package:fiber_backend_services/src/engine/kit.dart' as kit;

/// What the flows of the roles share, built once by `AuthCapability.initialize`
/// and replaced whole by the next.
///
/// The roles, the sessions, the devices, the one-time tokens, the hasher
/// and the verifiers of Google and Apple are built together from one
/// [AuthSettings], so a test that opens `auth` again gets fresh ones, and
/// [dispose] releases what holds a connection.
///
/// ```dart
/// final runtime = await AuthRuntime.initialize(settings, roles: {'user': user}, hasher: PasswordHasher());
/// await runtime.sessions.start(accountId: id, role: 'user');
/// ```
final class AuthRuntime {
  /// The settings `auth` was initialized with.
  final AuthSettings settings;

  /// The roles, by name.
  final Map<String, AuthClient> roles;

  /// The password hasher.
  final PasswordHasher hasher;

  /// The passwords leaked from other services.
  final BreachedPasswords breaches;

  /// The calls to Apple about a person's tokens, or null when the project
  /// set no key of Sign in with Apple.
  final AppleTokens? apple;

  /// The emails, the SMS and the notices `auth` sends.
  late final AuthMessages messages = AuthMessages(settings.appUrl);

  /// The sessions.
  final Sessions sessions;

  /// The devices.
  final Devices devices = Devices();

  /// The one-time tokens.
  final OneTimeTokens tokens;

  /// The second factors.
  final Factors factors;

  /// The passkeys.
  final PasskeyStore passkeys = PasskeyStore();

  /// The domain of the passkeys and the origins of the settings, or null
  /// when the project serves no passkey.
  late final kit.PasskeyDomain? passkeyDomain = switch (settings.passkeyRpId) {
    final rpId? => kit.PasskeyDomain(rpId: rpId, origins: settings.passkeyOrigins.toList()),
    null => null,
  };

  /// The key pages a test put in place of the providers', by provider name,
  /// the map `AuthCapability.useProviderKeys` keeps filling.
  final Map<String, Uri> _providerKeys;

  /// The verifiers initialized so far, by provider name, each kept with
  /// its cached keys.
  final Map<String, Future<IdTokenVerifier>> _verifiers = {};

  /// The OpenID Connect providers met so far, by the name the roles give
  /// them.
  final Map<String, IdentityProvider> _openIdProviders = {};

  AuthRuntime._({
    required this.settings,
    required this.roles,
    required this.hasher,
    required this._providerKeys,
    required this.breaches,
    required this.apple,
  }) : sessions = Sessions(
         SessionKeys(
           current: settings.sessionSecret,
           previous: settings.previousSessionSecret,
         ),
       ),
       tokens = OneTimeTokens(settings.tokenSecret),
       factors = Factors(settings.tokenSecret);

  /// The services of [settings] for [roles], hashing with [hasher], with
  /// their own sessions and one-time tokens.
  static Future<AuthRuntime> initialize({
    required AuthSettings settings,
    required Map<String, AuthClient> roles,
    required PasswordHasher hasher,
    Map<String, Uri> providerKeys = const {},
    Uri? breachRange,
    Uri? appleBase,
  }) async => AuthRuntime._(
    settings: settings,
    roles: roles,
    hasher: hasher,
    providerKeys: providerKeys,
    breaches: await BreachedPasswords.initialize(base: breachRange),
    apple: switch (settings.appleSigning) {
      final signing? => await AppleTokens.initialize(
        signing: signing,
        tokenSecret: settings.tokenSecret,
        base: appleBase,
      ),
      null => null,
    },
  );

  /// Whether [role] refuses [password] as found in a leak; false at once
  /// for a role that does not check.
  Future<bool> refusesPassword({required AuthClient role, required String password}) async =>
      role.isBreachedPasswordRejected && await breaches.contains(password);

  /// The domain of the passkeys and the origins of the settings.
  ///
  /// Throws a [StateError] when the project serves no passkey, having
  /// neither `PASSKEY_RP_ID` nor `PUBLIC_URL`.
  kit.PasskeyDomain get webauthn => passkeyDomain ?? (throw unserved());

  /// The error of a call about passkeys in a project that serves none.
  static StateError unserved() => StateError('The project serves no passkey: set PASSKEY_RP_ID or PUBLIC_URL.');

  /// The name authenticator apps show for [role]: its own, the host of
  /// the application, or the name of the role.
  String issuerOf(AuthClient role) =>
      role.issuerName ??
      switch (settings.appUrl?.host) {
        final host? when host.isNotEmpty => host,
        _ => role.name,
      };

  /// The verifier of [provider], or null when the project has no client
  /// identifier there.
  Future<IdTokenVerifier?> verifier(IdentityProvider provider) async {
    final kept = _verifiers[provider.name];
    if (kept != null) return kept;
    final audiences = provider.clientIdsIn(settings);
    if (audiences.isEmpty) return null;
    final keys = _providerKeys[provider.name];
    return _verifiers[provider.name] = IdTokenVerifier.initialize(
      provider: keys == null ? provider : provider.withKeys(keys),
      audiences: audiences,
    );
  }

  /// The OpenID Connect provider [role] names [name], or null when the
  /// role does not name it.
  ///
  /// The settings of each provider are read once and kept with it, its
  /// client identifiers included.
  IdentityProvider? openIdProvider({required AuthClient role, required String name}) {
    if (!role.openIdProviders.contains(name)) return null;
    final kept = _openIdProviders[name];
    if (kept != null) return kept;
    final open = settings.openIdOf(name);
    if (open == null) return null;
    return _openIdProviders[name] = IdentityProvider.openId(
      openIdName: name,
      issuer: open.issuer,
      clientIds: open.clientIds,
    );
  }

  /// Closes the HTTP clients of the verifiers, of Apple and of the leaked
  /// passwords.
  Future<void> dispose() async {
    breaches.dispose();
    apple?.dispose();
    for (final verifier in _verifiers.values) {
      (await verifier).dispose();
    }
    _verifiers.clear();
  }
}
