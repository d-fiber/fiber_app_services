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

import 'package:fiber_backend_services/src/auth/account/account_claim.dart';
import 'package:fiber_backend_services/src/auth/account/admission.dart';
import 'package:fiber_backend_services/src/auth/account/lifecycle/account_bans.dart';
import 'package:fiber_backend_services/src/auth/account/lifecycle/account_creation.dart';
import 'package:fiber_backend_services/src/auth/auth_capability.dart';
import 'package:fiber_backend_services/src/auth/auth_client.dart';
import 'package:fiber_backend_services/src/auth/contact/contact.dart';
import 'package:fiber_backend_services/src/auth/device/device_proof.dart';
import 'package:fiber_backend_services/src/auth/device/devices.dart';
import 'package:fiber_backend_services/src/auth/limits/auth_limits.dart';
import 'package:fiber_backend_services/src/auth/message/mail/auth_notice.dart';
import 'package:fiber_backend_services/src/auth/runtime/auth_runtime.dart';
import 'package:fiber_backend_services/src/auth/session/token/session_tokens.dart';
import 'package:fiber_backend_services/src/auth/sign_in/pending_sign_up.dart';
import 'package:fiber_backend_services/src/auth/sign_in/provider_way.dart';
import 'package:fiber_backend_services/src/auth/sign_in/sign_in_result.dart';
import 'package:fiber_backend_services/src/auth/tables/gen/database.dart';
import 'package:fiber_backend_services/src/auth/token/token_purpose.dart';
import 'package:fiber_backend_services/src/database/table/write/write_result.dart';
import 'package:fiber_backend_services/src/diagnostics/logging/logger.dart';
import 'package:fiber_backend_services/src/engine/kit.dart' as kit;
import 'package:fiber_backend_services/src/rate_limit/rate_decision.dart';
import 'package:fiber_backend_services/src/rate_limit/rate_limit.dart';
import 'package:fiber_backend_services/src/rate_limit/rate_limiter.dart';
import 'package:fiber_backend_services/src/types/values/clock.dart';
import 'package:fiber_backend_services/src/types/values/identifier.dart';

/// The journal of `auth`, which names a password hashed again with the
/// current parameters, and a passkey whose counter went back.
const Logger _log = Logger('auth');

/// The purposes of the codes a confirmation spends.
const Set<TokenPurpose> _codes = {
  TokenPurpose.signIn,
  TokenPurpose.signUp,
  TokenPurpose.emailSignIn,
  TokenPurpose.phoneSignIn,
  TokenPurpose.phoneSignUp,
};

/// Runs a sign-in to [role] from [device], whose order the kit decides
/// from [entry], and answers how it ended, or null when a gate asks no
/// second factor.
///
/// The kit names each step and this function does it: it counts on the
/// limiters, reads and writes the tables, checks the password, the code or
/// the ticket, sends the codes and the notices, and opens the session.
/// [account] is the account a way in already proved, [password] the
/// password presented, [secret] the code or the ticket presented with its
/// [challenge], [payload] the fields a sign-up keeps until its code,
/// [fields] the rows of the project a sign-up by password writes, and [way]
/// the work of a sign-in through a provider.
///
/// ```dart
/// final result = await runSignIn(role: role, entry: kit.SignInEntry.password(email), device: device, password: password);
/// ```
Future<SignInResult?> runSignIn({
  required AuthClient role,
  required kit.SignInEntry entry,
  required DeviceProof device,
  Account? account,
  String? password,
  String? challenge,
  String? secret,
  String? payload,
  Map<String, Object?> fields = const {},
  ProviderWay? way,
}) async {
  final run = _SignInRun(
    role: role,
    device: device,
    account: account,
    password: password,
    challenge: challenge,
    secret: secret,
    payload: payload,
    fields: fields,
    way: way,
  );
  final steps = kit.SignInSteps(role: signInRole(role), entry: entry);
  try {
    var answer = const kit.SignInAnswer.nothing();
    while (true) {
      final step = steps.next(answer);
      if (step is kit.SignInLastStep) return await run.last(step);
      answer = await run.step(step);
    }
  } finally {
    steps.close();
  }
}

/// [role] as the steps of a sign-in depend on it.
kit.SignInRole signInRole(AuthClient role) => kit.SignInRole(
  name: role.name,
  isMfaRequired: role.isMfaRequired,
  isChallengingNewDevices: role.isNewDeviceChallenged,
  isCodeSendable: AuthCapability.runtime.messages.canSend(TokenPurpose.signIn),
);

/// [account] as a sign-in reads it, or null.
kit.SignInAccount? signInAccount(Account? account) => account == null
    ? null
    : kit.SignInAccount(
        id: account.id,
        role: account.role,
        email: account.email,
        emailVerifiedAt: account.emailVerifiedAt,
        phone: account.phone,
        phoneVerifiedAt: account.phoneVerifiedAt,
      );

/// The contact the kit names [contact].
Contact _contact(kit.SignInContact contact) => switch (contact) {
  kit.SignInContact.email => Contact.email,
  kit.SignInContact.phone => Contact.phone,
};

/// What one sign-in holds while the kit leads it.
final class _SignInRun {
  /// The role it opens.
  final AuthClient role;

  /// The device it comes from.
  final DeviceProof device;

  /// The password presented.
  final String? password;

  /// The challenge or the ticket presented.
  final String? challenge;

  /// The code presented.
  final String? secret;

  /// The fields of a sign-up, in JSON, given or kept with the hash of a
  /// sign-up by password.
  String? payload;

  /// The rows of the project a sign-up by password writes.
  final Map<String, Object?> fields;

  /// The hash of the password of a sign-up.
  String? hash;

  /// How the creation of the account of a sign-up by password ended.
  SignInResult? created;

  /// The work of a sign-in through a provider.
  final ProviderWay? way;

  /// The account read or proven.
  Account? account;

  /// The password read.
  Credential? credential;

  /// The token spent or checked.
  PendingToken? token;

  /// The decision of the last limiter.
  RateDecision? decision;

  /// The session opened.
  SessionTokens? session;

  /// The recovery codes of an app just confirmed.
  List<String>? recoveryCodes;

  /// The account a sign-up will create.
  Account? fresh;

  /// The password and fields a sign-up kept.
  Object? pending;

  /// A sign-in to [role] from [device], of [account] when a way in proved
  /// it.
  _SignInRun({
    required this.role,
    required this.device,
    required this.account,
    required this.password,
    required this.challenge,
    required this.secret,
    required this.payload,
    required this.fields,
    required this.way,
  });

  /// The runtime of `auth`.
  AuthRuntime get runtime => AuthCapability.runtime;

  /// The account read or proven, which a step about it needs.
  Account get held => account!;

  /// Does [step] and answers it.
  Future<kit.SignInAnswer> step(kit.SignInStep step) async {
    switch (step) {
      case kit.SignInLimitStep(:final limit, :final bucket):
        decision = await RateLimiter.port(_limit(limit), bucket ?? AuthLimits.callerBucket());
        return kit.SignInAnswer.whether(isTrue: decision is Limited);
      case kit.SignInLimitCodeStep(:final contact, :final address):
        final found = _contact(contact);
        decision = await AuthLimits.firstLimited([
          BucketLimit(limit: found.callerLimit(role), bucket: AuthLimits.callerBucket()),
          ...found.limitsOf(role: role, address: address),
        ]);
        return kit.SignInAnswer.whether(isTrue: decision is Limited);
      case kit.SignInRefundStep(:final limit, :final bucket):
        await RateLimiter.refundPort(_limit(limit), bucket);
      case kit.SignInHolderStep(:final contact, :final address):
        account = await _contact(contact).holder(role: role.name, address: address);
        return kit.SignInAnswer.account(signInAccount(account));
      case kit.SignInCredentialStep():
        credential = await credentialTable.where((o) => o.accountId.eq(held.id)..provider.eq('password')).one();
        return kit.SignInAnswer.whether(isTrue: credential?.secret != null);
      case kit.SignInVerifyStep(:final isDecoy):
        final stored = credential?.secret;
        if (isDecoy || stored == null) {
          await runtime.hasher.verifyNothing(password!);
          return const kit.SignInAnswer.whether(isTrue: false);
        }
        return kit.SignInAnswer.whether(
          isTrue: await runtime.hasher.verify(password: password!, encoded: stored),
        );
      case kit.SignInRehashStep():
        await _rehash();
      case kit.SignInBanStep():
        return kit.SignInAnswer.reason(await banReasonOf(held));
      case kit.SignInAdmissionStep():
        return kit.SignInAnswer.reason(_reason(await role.admission(held)));
      case kit.SignInFactorEnabledStep():
        return kit.SignInAnswer.whether(isTrue: await runtime.factors.enabled(held.id));
      case kit.SignInStandingStep():
        return kit.SignInAnswer.whether(
          isTrue: await runtime.devices.standing(accountId: held.id, proof: device) is TrustedDevice,
        );
      case kit.SignInOpenStep():
        final trust = await runtime.devices.trust(accountId: held.id, proof: device);
        final trusted = trust.device;
        final token = trust.token;
        session = await runtime.sessions.start(
          accountId: held.id,
          role: role.name,
          deviceId: trusted.id,
          deviceToken: token,
        );
      case kit.SignInRereadStep():
        final reading = accountTable.key(held.id).get();
        final banning = banReasonOf(held);
        await Future.wait<Object?>([reading, banning]);
        return kit.SignInAnswer.reread(account: signInAccount(await reading), banned: await banning);
      case kit.SignInRevokeStep():
        await runtime.sessions.revoke(session!.sessionId);
      case kit.SignInNotifyStep(:final notice):
        await runtime.messages.notify(
          role: role,
          account: held,
          kind: switch (notice) {
            kit.SignInNotice.newDevice => AuthNoticeKind.newDevice,
            kit.SignInNotice.mfaEnabled => AuthNoticeKind.mfaEnabled,
            kit.SignInNotice.recoveryCodeUsed => AuthNoticeKind.recoveryCodeUsed,
            kit.SignInNotice.accountExists => AuthNoticeKind.accountExists,
          },
        );
      case kit.SignInSpendCodeStep():
        token = await runtime.tokens.spendCode(
          id: PendingTokenId(challenge!),
          code: secret!,
          role: role.name,
          purposes: _codes,
          deviceKey: device.id,
        );
        return kit.SignInAnswer.token(_token(token));
      case kit.SignInCheckTicketStep():
        token = await runtime.tokens.checkTicket(
          challenge!,
          role: role.name,
          purposes: const {TokenPurpose.secondFactor, TokenPurpose.mfaEnrollment},
          deviceKey: device.id,
        );
        return kit.SignInAnswer.token(_token(token));
      case kit.SignInFindStep(account: final id):
        account = await accountTable.key(AccountId(id)).get();
        return kit.SignInAnswer.account(signInAccount(account));
      case kit.SignInClaimStep():
        await claimAccount(held.id);
      case kit.SignInMarkProvenStep(:final contact):
        final written = switch (await _contact(contact).markProven(account: held, now: Clock.now())) {
          Written(value: [final row, ...]) => row,
          _ => null,
        };
        if (written != null) account = written;
        return kit.SignInAnswer.account(signInAccount(written));
      case kit.SignInRevokeAllStep():
        await runtime.sessions.account(held.id).revoke();
      case kit.SignInAdmitNewStep(:final contact, :final address):
        pending = jsonDecode(token?.payload ?? '{}');
        final created = _contact(contact)
            .newAccount(id: AccountId(Identifier.next()), role: role.name, address: address, now: Clock.now());
        fresh = created;
        return kit.SignInAnswer.reason(_reason(await role.admission(created)));
      case kit.SignInAppCodeStep(:final isEnrolling):
        final factors = runtime.factors;
        return kit.SignInAnswer.whether(
          isTrue: isEnrolling
              ? await factors.confirm(held.id, secret!)
              : await factors.verify(accountId: held.id, code: secret!),
        );
      case kit.SignInRecoveryCodeStep():
        return kit.SignInAnswer.whether(
          isTrue: await runtime.factors.spendRecoveryCode(accountId: held.id, code: secret!),
        );
      case kit.SignInRemoveTicketStep():
        return kit.SignInAnswer.whether(isTrue: await runtime.tokens.remove(token!.id));
      case kit.SignInNewRecoveryCodesStep():
        recoveryCodes = await runtime.factors.newRecoveryCodes(held.id);
      case kit.SignInIdentifyStep():
        return way!.identify();
      case kit.SignInSpendNonceStep():
        return way!.spendNonce();
      case kit.SignInExchangeStep():
        return way!.exchange();
      case kit.SignInLinkedStep(:final method, :final subject):
        return way!.linked(method: method, subject: subject);
      case kit.SignInResealStep():
        await way!.reseal(held);
      case kit.SignInLinkStep():
        return way!.link(held);
      case kit.SignInAdmitIdentityStep(:final email):
        return way!.admit(email: email);
      case kit.SignInCreateIdentityStep():
        return way!.create();
      case kit.SignInDropStep():
        await way!.drop();
      case kit.SignInSpendChallengeStep(:final challenge):
        final spent = await runtime.tokens.spendChallenge(
          challenge: challenge,
          role: role.name,
          purpose: TokenPurpose.passkeySignIn,
          deviceKey: device.id,
        );
        return kit.SignInAnswer.whether(isTrue: spent != null);
      case kit.SignInFindPasskeyStep(:final credential):
        final passkey = await runtime.passkeys.credentialId(credential).get();
        return kit.SignInAnswer.passkey(
          passkey == null
              ? null
              : kit.SignInPasskey(
                  id: passkey.id,
                  account: passkey.accountId,
                  publicKey: passkey.publicKey,
                  signCount: passkey.signCount,
                ),
        );
      case kit.SignInUsePasskeyStep(:final passkey, :final signCount, :final isCounted):
        return kit.SignInAnswer.whether(
          isTrue: await runtime.passkeys.used(id: PasskeyId(passkey), signCount: signCount, isCounted: isCounted),
        );
      case kit.SignInCopiedPasskeyStep(:final account, :final passkey):
        _log.warning(
          message: 'passkey counter went back, a copy may be in use',
          fields: {'account': account, 'passkey': passkey},
        );
      case kit.SignInAdmitSignUpStep(:final address):
        final account = Account(
          id: AccountId(Identifier.next()),
          role: role.name,
          email: address,
          createdAt: Clock.now(),
        );
        fresh = account;
        return kit.SignInAnswer.reason(_reason(await role.admission(account)));
      case kit.SignInBreachedStep():
        return kit.SignInAnswer.whether(
          isTrue: await runtime.refusesPassword(role: role, password: password!),
        );
      case kit.SignInHashStep():
        hash = await runtime.hasher.hash(password!);
      case kit.SignInKeepFieldsStep():
        payload = pendingSignUp(hash: hash, fields: fields);
        return kit.SignInAnswer.whether(isTrue: payload != null);
      case kit.SignInCreatePasswordStep():
        final result = await createAccount(
          role: role,
          account: fresh!,
          credential: NewCredential(provider: 'password', secret: hash),
          device: device,
          fields: fields,
          method: 'password',
        );
        created = result;
        return kit.SignInAnswer.whether(isTrue: result is SignedIn);
      case kit.SignInProveEmailStep():
        await AuthCapability.requestEmailVerification(fresh!.id);
      case kit.SignInLastStep():
        throw StateError('A last step of a sign-in is not an intermediate one: $step.');
    }
    return const kit.SignInAnswer.nothing();
  }

  /// Does the last [step] and answers how the sign-in ended.
  Future<SignInResult?> last(kit.SignInLastStep step) async {
    switch (step) {
      case kit.SignInRequireMfaStep(:final method):
        return MfaRequired(
          await runtime.tokens.ticket(
            role: role.name,
            purpose: TokenPurpose.secondFactor,
            accountId: held.id,
            deviceKey: device.id,
            payload: jsonEncode({'method': method}),
          ),
        );
      case kit.SignInEnrollMfaStep(:final method):
        final app = await runtime.factors.start(held, issuer: runtime.issuerOf(role));
        return MfaEnrollmentRequired(
          challenge: await runtime.tokens.ticket(
            role: role.name,
            purpose: TokenPurpose.mfaEnrollment,
            accountId: held.id,
            deviceKey: device.id,
            payload: jsonEncode({'method': method}),
          ),
          secret: app.secret,
          uri: app.uri,
        );
      case kit.SignInChallengeDeviceStep(:final email):
        final issued = await runtime.tokens.code(
          role: role.name,
          purpose: TokenPurpose.signIn,
          target: email,
          deviceKey: device.id,
          accountId: held.id,
        );
        final challengeId = issued.challenge;
        final code = issued.code;
        await runtime.messages.send(
          role: role,
          purpose: TokenPurpose.signIn,
          email: email,
          secret: code,
          accountId: held.id,
        );
        return ChallengeRequired(challengeId);
      case kit.SignInSignedInStep(:final method):
        final callbacks = AuthCapability.callbacks;
        await callbacks.tell(callbacks: callbacks.signedIn, accountId: held.id, role: role.name, method: method);
        return SignedIn(session: session!, recoveryCodes: recoveryCodes);
      case kit.SignInCreateStep(:final contact):
        return _create(_contact(contact));
      case kit.SignInSendCodeStep(:final contact, :final purpose, :final address, account: final id):
        final found = _contact(contact);
        final accountId = id == null ? null : AccountId(id);
        final reason = TokenPurpose.values.byName(purpose);
        final issued = await runtime.tokens.code(
          role: role.name,
          purpose: reason,
          target: address,
          deviceKey: device.id,
          accountId: accountId,
          payload: accountId == null ? payload : null,
        );
        final challengeId = issued.challenge;
        final code = issued.code;
        await found.deliver(
          messages: runtime.messages,
          role: role,
          purpose: reason,
          address: address,
          secret: code,
          accountId: accountId,
        );
        return ChallengeRequired(challengeId);
      case kit.SignInPassStep():
        return null;
      case kit.SignInRefuseStep(:final denial, :final detail):
        return SignInRefused(
          reason: switch (denial) {
            kit.SignInDenial.invalidCredentials => SignInRefusal.invalidCredentials,
            kit.SignInDenial.banned => SignInRefusal.banned,
            kit.SignInDenial.notAdmitted => SignInRefusal.notAdmitted,
            kit.SignInDenial.invalidInput => SignInRefusal.invalidInput,
            kit.SignInDenial.providerUnavailable => SignInRefusal.providerUnavailable,
            kit.SignInDenial.breachedPassword => SignInRefusal.breachedPassword,
            kit.SignInDenial.mailUnavailable => SignInRefusal.mailUnavailable,
            kit.SignInDenial.smsUnavailable => SignInRefusal.smsUnavailable,
          },
          detail: detail,
        );
      case kit.SignInRefuseLimitedStep():
        return SignInRefused.limited(decision! as Limited);
      case kit.SignInIssueNonceStep():
        return NonceIssued(
          await runtime.tokens.challenge(role: role.name, purpose: TokenPurpose.providerNonce, deviceKey: device.id),
        );
      case kit.SignInCreatedStep():
        return way!.created;
      case kit.SignInUnservedStep():
        throw AuthRuntime.unserved();
      case kit.SignInDecoyStep():
        return ChallengeRequired(runtime.tokens.decoy());
      case kit.SignInSignedUpStep():
        return created!;
      case kit.SignInPasskeyChallengeStep():
        final challenge = await runtime.tokens.challenge(
          role: role.name,
          purpose: TokenPurpose.passkeySignIn,
          deviceKey: device.id,
        );
        return PasskeyChallenge(
          jsonDecode(kit.passkeySignInOptions(challenge: challenge, rpId: runtime.webauthn.rpId))
              as Map<String, Object?>,
        );
    }
  }

  /// Hashes the password read again when its parameters changed.
  Future<void> _rehash() async {
    final stored = credential?.secret;
    if (stored == null || !runtime.hasher.needsRehash(stored)) return;
    final rehashed = await runtime.hasher.hash(password!);
    await credentialTable
        .where((o) => o.id.eq(credential!.id))
        .update((o) => o.secret(rehashed)..updatedAt(Clock.now()));
    _log.info(message: 'password rehashed', fields: {'account': held.id});
  }

  /// Creates the account of the sign-up whose code was just spent, with the
  /// address of [contact] the code proved, and the password and fields the
  /// sign-up kept.
  Future<SignInResult> _create(Contact contact) {
    final password = switch (pending) {
      {'password': final String hash, 'fields': Map<String, Object?> _} => hash,
      _ => null,
    };
    final fields = switch (pending) {
      {'fields': final Map<String, Object?> f} => f,
      _ => const <String, Object?>{},
    };
    return createAccount(
      role: role,
      account: fresh!,
      credential: password == null ? null : NewCredential(provider: 'password', secret: password),
      device: device,
      fields: fields,
      method: password == null ? contact.name : 'password',
    );
  }

  /// The limit of [role] the kit names [limit].
  RateLimit _limit(kit.SignInLimit limit) => switch (limit) {
    kit.SignInLimit.signInCaller => AuthLimits.signInCaller(role.name),
    kit.SignInLimit.signInTarget => AuthLimits.signInTarget(role.name),
    kit.SignInLimit.secondFactor => AuthLimits.secondFactor(role.name),
    kit.SignInLimit.codeSent => AuthLimits.codeSent(role.name),
    kit.SignInLimit.signUpCaller => AuthLimits.signUpCaller(role.name),
    kit.SignInLimit.signUpTarget => AuthLimits.signUpTarget(role.name),
  };

  /// The reason [admission] refuses, or null when it admits.
  static String? _reason(Admission admission) => switch (admission) {
    NotAdmitted(:final reason) => reason,
    Admitted() => null,
  };

  /// [token] as the kit reads it, or null.
  static kit.SignInToken? _token(PendingToken? token) => token == null
      ? null
      : kit.SignInToken(
          purpose: token.purpose.name,
          account: token.accountId,
          target: token.target,
          payload: token.payload,
        );
}
