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

/// The order of the checks of a sign-in as the kit decides it, the same in
/// every language: a password, the sending and the confirmation of a code
/// by email or SMS, the second factor of an authenticator app, the nonce and
/// the sign-in of a provider (Google, Apple, OpenID Connect), a sign-up by
/// password, and the last
/// steps every way in shares (the ban, the admission of the role, the second
/// factor, the device, the session, and the account read again once the
/// session is written).
///
/// The host keeps its tables, its limiters, its hasher, its codes and its
/// messages; at each [SignInStep] it does what the step says and answers
/// with a [SignInAnswer], until a step that ends the sign-in
/// ([SignInStep.isLast]). Times keep their microseconds, as Postgres keeps
/// them.
///
/// ```dart
/// final steps = SignInSteps(role, const SignInEntry.password('ada@example.com'));
/// try {
///   var step = steps.next(const SignInAnswer.nothing()); // SignInLimitStep
///   step = steps.next(const SignInAnswer.whether(isTrue: true)); // SignInRefuseLimitedStep
/// } finally {
///   steps.close();
/// }
/// ```
library;

import 'package:fiber_backend_services/src/engine/kit/call/call.dart';
import 'package:fiber_backend_services/src/engine/kit/call/codec.dart';
import 'package:fiber_backend_services/src/engine/kit/capabilities/security/passkey.dart';
import 'package:meta/meta.dart';

/// The numbers of the operations of a sign-in.
abstract final class _Op {
  /// Opens a sign-in, answering its handle.
  static const int open = 0x2901;

  /// Gives the answer to the last step and takes the next one.
  static const int next = 0x2902;
}

/// An address a code is sent to.
enum SignInContact {
  /// An email address.
  email,

  /// A phone number.
  phone,
}

/// What a way in already knows of the device a session opens on.
enum SignInCheck {
  /// A password proved the person but nothing proved the device.
  challenge,

  /// A provider or a second factor proved the person.
  notice,

  /// A code sent to the owner was confirmed from this very device.
  proven,
}

/// A limiter a step counts on.
enum SignInLimit {
  /// The sign-ins of one caller.
  signInCaller,

  /// The failed sign-ins aimed at one address.
  signInTarget,

  /// The wrong second factors of one account.
  secondFactor,

  /// The codes sent to one account for its new devices.
  codeSent,

  /// The sign-ups of one caller.
  signUpCaller,

  /// The sign-ups aimed at one address.
  signUpTarget,
}

/// A notice sent to the owner of an account.
enum SignInNotice {
  /// A session opened on a device the account did not know.
  newDevice,

  /// An authenticator app was confirmed.
  mfaEnabled,

  /// A recovery code was spent.
  recoveryCodeUsed,

  /// Someone tried to sign up with the address of the account.
  accountExists,
}

/// Why the kit refuses a sign-in.
enum SignInDenial {
  /// The credentials, the code or the ticket do not hold.
  invalidCredentials,

  /// The account is banned.
  banned,

  /// The role does not admit the account.
  notAdmitted,

  /// The address or the fields cannot be used.
  invalidInput,

  /// The provider cannot be reached.
  providerUnavailable,

  /// The password was found in a leak, in a role that refuses them.
  breachedPassword,

  /// No email can leave, in a role that proves the email of a new account
  /// before it exists, or for a code asked by email: the server needs its
  /// mail.
  mailUnavailable,

  /// No SMS can leave, for a code asked by phone: the server needs its SMS
  /// provider.
  smsUnavailable,
}

/// The role a sign-in opens, as far as its steps depend on it.
@immutable
final class SignInRole {
  /// Its name.
  final String name;

  /// Whether every account of the role needs an authenticator app.
  final bool isMfaRequired;

  /// Whether a device not trusted yet confirms a code.
  final bool isChallengingNewDevices;

  /// Whether a code of a new device can be sent by email.
  final bool isCodeSendable;

  /// The role [name]: whether it [isMfaRequired], [isChallengingNewDevices]
  /// and [isCodeSendable].
  const SignInRole({
    required this.name,
    required this.isMfaRequired,
    required this.isChallengingNewDevices,
    required this.isCodeSendable,
  });
}

/// An account as a sign-in reads it: what decides who it is and whether it
/// still holds what the sign-in proved.
@immutable
final class SignInAccount {
  /// Its identifier.
  final String id;

  /// Its role.
  final String role;

  /// Its email, if any.
  final String? email;

  /// When its email was proven, if it was.
  final DateTime? emailVerifiedAt;

  /// Its phone, if any.
  final String? phone;

  /// When its phone was proven, if it was.
  final DateTime? phoneVerifiedAt;

  /// The account [id] of [role], with its [email] and [phone] and when
  /// each was proven.
  const SignInAccount({
    required this.id,
    required this.role,
    this.email,
    this.emailVerifiedAt,
    this.phone,
    this.phoneVerifiedAt,
  });

  /// Writes this account, as the kit reads it.
  void _write(KitWriter arguments) {
    arguments
      ..text(id)
      ..text(role)
      ..optionalText(email);
    _proof(arguments: arguments, at: emailVerifiedAt);
    arguments.optionalText(phone);
    _proof(arguments: arguments, at: phoneVerifiedAt);
  }

  /// Writes when an address was proven, if it was.
  static void _proof({required KitWriter arguments, required DateTime? at}) {
    if (at == null) {
      arguments.u8(0);
    } else {
      arguments
        ..u8(1)
        ..i64(at.microsecondsSinceEpoch);
    }
  }
}

/// A one-time token a code or a ticket named, once spent or checked.
@immutable
final class SignInToken {
  /// Its purpose.
  final String purpose;

  /// The account it is for, if any.
  final String? account;

  /// The address it was sent to.
  final String target;

  /// What it carries, if anything.
  final String? payload;

  /// The token of [purpose], for [account], sent to [target], carrying
  /// [payload].
  const SignInToken({required this.purpose, required this.target, this.account, this.payload});
}

/// The person a provider's identity token names, once checked.
@immutable
final class SignInIdentity {
  /// The method: `google`, `apple`, or `openid:` and the name of the
  /// provider.
  final String method;

  /// The identifier of the person at the provider.
  final String subject;

  /// The email the token carries, as given.
  final String? email;

  /// Whether the provider says it proved the email.
  final bool isEmailVerified;

  /// The person [subject] at the provider the session will name [method],
  /// with the [email] the token carries, which [isEmailVerified] when the
  /// provider says it proved it.
  const SignInIdentity({required this.method, required this.subject, required this.isEmailVerified, this.email});
}

/// A passkey as the store keeps it.
@immutable
final class SignInPasskey {
  /// The identifier of the passkey.
  final String id;

  /// The account that holds it.
  final String account;

  /// Its COSE key, in base64url.
  final String publicKey;

  /// The count it last signed, zero for a passkey that does not count.
  final int signCount;

  /// The passkey [id] of [account], of the COSE key [publicKey], which
  /// last signed [signCount].
  const SignInPasskey({required this.id, required this.account, required this.publicKey, required this.signCount});
}

/// Where a sign-in starts.
@immutable
final class SignInEntry {
  /// The number of the entry.
  final int _code;

  /// The email, the address, the method or the credential.
  final String? _text;

  /// The password of a sign-up.
  final String? _password;

  /// The domain of the passkeys.
  final PasskeyDomain? _domain;

  /// The contact of a code.
  final SignInContact? _contact;

  /// The account proven.
  final SignInAccount? _account;

  /// What the way in knows of the device.
  final SignInCheck? _check;

  /// Whether the fields of a sign-up can wait, Apple's code is traded,
  /// passkeys are served, or a sign-up proves the email first.
  final bool _isFlag;

  /// Whether an authorization code was presented.
  final bool _isOther;

  /// A password presented with [email], as typed.
  const SignInEntry.password(String email) : this._(code: 0, text: email);

  /// A code to send to [address] of [contact], normalized, or null when it
  /// cannot be; [isFieldsKept] says whether the fields of a sign-up can
  /// wait in the code, and [isSmsSendable] whether an SMS can leave, read
  /// only for a code by phone, which is refused with
  /// [SignInDenial.smsUnavailable] before any limiter when none can.
  ///
  /// ```dart
  /// SignInEntry.sendCode(SignInContact.phone, address: '+33612345678', isFieldsKept: true, isSmsSendable: false);
  /// ```
  const SignInEntry.sendCode({
    required SignInContact contact,
    required String? address,
    required bool isFieldsKept,
    required bool isSmsSendable,
  }) : this._(code: 1, contact: contact, text: address, isFlag: isFieldsKept, isOther: isSmsSendable);

  /// A code sent by email or SMS, confirmed.
  const SignInEntry.confirm() : this._(code: 2);

  /// The second factor of a ticket.
  const SignInEntry.secondFactor() : this._(code: 3);

  /// The last steps of a way in that proved [account]: the ban, the
  /// admission, the second factor, the device and the session.
  const SignInEntry.open({required SignInAccount account, required SignInCheck check, required String method})
    : this._(code: 4, account: account, check: check, text: method);

  /// The ban, the admission, the device and the session of [account],
  /// whose way in asks no second factor.
  const SignInEntry.enter({required SignInAccount account, required SignInCheck check, required String method})
    : this._(code: 5, account: account, check: check, text: method);

  /// The second factor [account] gives before its session opens, if any.
  const SignInEntry.gate({required SignInAccount account, required String method})
    : this._(code: 6, account: account, text: method);

  /// The nonce of a sign-in through a provider.
  const SignInEntry.nonce() : this._(code: 7);

  /// A sign-in through a provider, which trades Apple's authorization code
  /// when [isApple] (Apple, with a key of Sign in with Apple), and was
  /// presented one when [isCodePresent].
  const SignInEntry.provider({required bool isApple, required bool isCodePresent})
    : this._(code: 8, isFlag: isApple, isOther: isCodePresent);

  /// The options of a sign-in by passkey, of a project that serves
  /// passkeys when [isServed].
  const SignInEntry.passkeyOptions({required bool isServed}) : this._(code: 9, isFlag: isServed);

  /// A sign-in by the passkey [credential], the JSON of
  /// `PublicKeyCredential.toJSON()`, on [domain], or on none when the
  /// project serves no passkey.
  const SignInEntry.passkey({required PasskeyDomain? domain, required String credential})
    : this._(code: 10, domain: domain, text: credential);

  /// A sign-up by [password] with [email], as typed, in a role that proves
  /// the email before the account exists when [isProvingFirst].
  const SignInEntry.signUp({required String email, required String password, required bool isProvingFirst})
    : this._(code: 11, text: email, password: password, isFlag: isProvingFirst);

  const SignInEntry._({
    required this._code,
    this._text,
    this._password,
    this._contact,
    this._account,
    this._check,
    this._isFlag = false,
    this._isOther = false,
    this._domain,
  });

  /// Writes this entry, as the kit reads it.
  void _write(KitWriter arguments) {
    arguments.u8(_code);
    switch (_code) {
      case 0:
        arguments.text(_text!);
      case 1:
        arguments
          ..u8(_contact!.index)
          ..optionalText(_text)
          ..u8(_isFlag ? 1 : 0)
          ..u8(_isOther ? 1 : 0);
      case 4 || 5:
        _account!._write(arguments);
        arguments
          ..u8(_check!.index)
          ..text(_text!);
      case 6:
        _account!._write(arguments);
        arguments.text(_text!);
      case 8:
        arguments
          ..u8(_isFlag ? 1 : 0)
          ..u8(_isOther ? 1 : 0);
      case 9:
        arguments.u8(_isFlag ? 1 : 0);
      case 10:
        final domain = _domain;
        if (domain == null) {
          arguments.u8(0);
        } else {
          arguments
            ..u8(1)
            ..text(domain.rpId)
            ..texts(domain.origins);
        }
        arguments.text(_text!);
      case 11:
        arguments
          ..text(_text!)
          ..text(_password!)
          ..u8(_isFlag ? 1 : 0);
    }
  }
}

/// What the host answers to the last [SignInStep].
@immutable
final class SignInAnswer {
  /// The number of the answer.
  final int _code;

  /// Yes or no.
  final bool _isTrue;

  /// The account read.
  final SignInAccount? _account;

  /// The reason, or the ban of an account read again.
  final String? _text;

  /// The token spent or checked.
  final SignInToken? _token;

  /// The identity a token names.
  final SignInIdentity? _identity;

  /// The passkey of a credential.
  final SignInPasskey? _passkey;

  /// Nothing to say: the first call, and after the steps that only act.
  const SignInAnswer.nothing() : this._(code: 0);

  /// Yes ([isTrue]) or no.
  const SignInAnswer.whether({required bool isTrue}) : this._(code: 1, isTrue: isTrue);

  /// The [account] read, or null when there is none.
  const SignInAnswer.account(SignInAccount? account) : this._(code: 2, account: account);

  /// The [reason] of a ban or of the role, or null when there is none.
  const SignInAnswer.reason(String? reason) : this._(code: 3, text: reason);

  /// The [account] read again, or null when it is gone, and the reason it
  /// is [banned], if it is.
  const SignInAnswer.reread({required SignInAccount? account, required String? banned})
    : this._(code: 4, account: account, text: banned);

  /// The [token] spent or checked, or null when there is none.
  const SignInAnswer.token(SignInToken? token) : this._(code: 5, token: token);

  /// The [identity] a token names, or null when it does not verify.
  const SignInAnswer.identity(SignInIdentity? identity) : this._(code: 6, identity: identity);

  /// The provider cannot be reached.
  const SignInAnswer.unavailable() : this._(code: 7);

  /// The person [subject] Apple's grant names, or null when Apple refused
  /// the code.
  const SignInAnswer.grant(String? subject) : this._(code: 8, text: subject);

  /// The [account] a credential links, or null when none does.
  const SignInAnswer.linked(String? account) : this._(code: 9, text: account);

  /// The [passkey] of a credential, or null when none is registered.
  const SignInAnswer.passkey(SignInPasskey? passkey) : this._(code: 10, passkey: passkey);

  const SignInAnswer._({
    required this._code,
    this._isTrue = false,
    this._account,
    this._text,
    this._token,
    this._identity,
    this._passkey,
  });

  /// Writes this answer, as the kit reads it.
  void _write(KitWriter arguments) {
    arguments.u8(_code);
    switch (_code) {
      case 1:
        arguments.u8(_isTrue ? 1 : 0);
      case 2:
        _found(arguments);
      case 3:
        arguments.optionalText(_text);
      case 4:
        _found(arguments);
        arguments.optionalText(_text);
      case 5:
        final token = _token;
        if (token == null) {
          arguments.u8(0);
        } else {
          arguments
            ..u8(1)
            ..text(token.purpose)
            ..optionalText(token.account)
            ..text(token.target)
            ..optionalText(token.payload);
        }
      case 6:
        final identity = _identity;
        if (identity == null) {
          arguments.u8(0);
        } else {
          arguments
            ..u8(1)
            ..text(identity.method)
            ..text(identity.subject)
            ..optionalText(identity.email)
            ..u8(identity.isEmailVerified ? 1 : 0);
        }
      case 8 || 9:
        arguments.optionalText(_text);
      case 10:
        final passkey = _passkey;
        if (passkey == null) {
          arguments.u8(0);
        } else {
          arguments
            ..u8(1)
            ..text(passkey.id)
            ..text(passkey.account)
            ..text(passkey.publicKey)
            ..i64(passkey.signCount);
        }
    }
  }

  /// Writes the account read, or its absence.
  void _found(KitWriter arguments) {
    final account = _account;
    if (account == null) {
      arguments.u8(0);
    } else {
      arguments.u8(1);
      account._write(arguments);
    }
  }
}

/// What the host does next for a [SignInSteps].
sealed class SignInStep {
  /// A step of a sign-in.
  const SignInStep();

  /// Whether the sign-in is over once this step is done.
  bool get isLast => false;
}

/// A step that ends the sign-in.
sealed class SignInLastStep extends SignInStep {
  /// A last step.
  const SignInLastStep();

  @override
  bool get isLast => true;
}

/// Counts on [limit] for [bucket], or for the caller when null; answer
/// [SignInAnswer.whether], true when it refuses.
final class SignInLimitStep extends SignInStep {
  /// The limiter.
  final SignInLimit limit;

  /// The bucket, or null for the address of the caller.
  final String? bucket;

  /// Counts on [limit].
  const SignInLimitStep({required this.limit, this.bucket});
}

/// Counts the limiters of a code sent to [address] of [contact], the
/// caller first, up to the first that refuses; answer
/// [SignInAnswer.whether], true when one refuses.
final class SignInLimitCodeStep extends SignInStep {
  /// The contact.
  final SignInContact contact;

  /// The address.
  final String address;

  /// Counts the limiters of a code to [address].
  const SignInLimitCodeStep({required this.contact, required this.address});
}

/// Gives back the attempt counted on [limit] for [bucket]; answer
/// [SignInAnswer.nothing].
final class SignInRefundStep extends SignInStep {
  /// The limiter.
  final SignInLimit limit;

  /// The bucket.
  final String bucket;

  /// Gives back an attempt on [limit].
  const SignInRefundStep({required this.limit, required this.bucket});
}

/// Reads the account of the role that holds [address] of [contact];
/// answer [SignInAnswer.account].
final class SignInHolderStep extends SignInStep {
  /// The contact.
  final SignInContact contact;

  /// The address.
  final String address;

  /// Reads the holder of [address].
  const SignInHolderStep({required this.contact, required this.address});
}

/// A step about one [account].
sealed class SignInAccountStep extends SignInStep {
  /// The account.
  final String account;

  /// A step about [account].
  const SignInAccountStep(this.account);
}

/// Reads the password of [account]; answer [SignInAnswer.whether], true
/// when it has one.
final class SignInCredentialStep extends SignInAccountStep {
  /// Reads the password of [account].
  const SignInCredentialStep(super.account);
}

/// Checks the password presented against the one read, or against a decoy
/// when [isDecoy], which never holds; answer [SignInAnswer.whether].
final class SignInVerifyStep extends SignInStep {
  /// Whether no password was read.
  final bool isDecoy;

  /// Checks the password.
  const SignInVerifyStep({required this.isDecoy});
}

/// Hashes the password again when its parameters changed; answer
/// [SignInAnswer.nothing].
final class SignInRehashStep extends SignInStep {
  /// Hashes the password again if due.
  const SignInRehashStep();
}

/// Reads why [account] is banned; answer [SignInAnswer.reason].
final class SignInBanStep extends SignInAccountStep {
  /// Reads the ban of [account].
  const SignInBanStep(super.account);
}

/// Asks whether the role admits [account]; answer [SignInAnswer.reason],
/// the reason it does not.
final class SignInAdmissionStep extends SignInAccountStep {
  /// Asks the admission of [account].
  const SignInAdmissionStep(super.account);
}

/// Asks whether [account] has a confirmed authenticator app; answer
/// [SignInAnswer.whether].
final class SignInFactorEnabledStep extends SignInAccountStep {
  /// Asks whether [account] has an app.
  const SignInFactorEnabledStep(super.account);
}

/// Issues the ticket of the second factor of [account], which keeps
/// [method]: the sign-in is over.
final class SignInRequireMfaStep extends SignInLastStep {
  /// The account.
  final String account;

  /// The method the session will be told.
  final String method;

  /// Requires the second factor of [account].
  const SignInRequireMfaStep({required this.account, required this.method});
}

/// Starts an authenticator app for [account] and issues the ticket of its
/// enrollment, which keeps [method]: the sign-in is over.
final class SignInEnrollMfaStep extends SignInLastStep {
  /// The account.
  final String account;

  /// The method the session will be told.
  final String method;

  /// Enrolls an app for [account].
  const SignInEnrollMfaStep({required this.account, required this.method});
}

/// Asks whether the device is trusted by [account]; answer
/// [SignInAnswer.whether].
final class SignInStandingStep extends SignInAccountStep {
  /// Asks whether [account] trusts the device.
  const SignInStandingStep(super.account);
}

/// Sends a code to [email] that the new device confirms: the sign-in is
/// over.
final class SignInChallengeDeviceStep extends SignInLastStep {
  /// The account.
  final String account;

  /// Its email.
  final String email;

  /// Challenges the device of [account].
  const SignInChallengeDeviceStep({required this.account, required this.email});
}

/// Trusts the device and opens the session of [account]; answer
/// [SignInAnswer.nothing].
final class SignInOpenStep extends SignInAccountStep {
  /// Opens the session of [account].
  const SignInOpenStep(super.account);
}

/// Reads [account] and its ban again; answer [SignInAnswer.reread].
final class SignInRereadStep extends SignInAccountStep {
  /// Reads [account] again.
  const SignInRereadStep(super.account);
}

/// Closes the session just opened; answer [SignInAnswer.nothing].
final class SignInRevokeStep extends SignInStep {
  /// Closes the session.
  const SignInRevokeStep();
}

/// Sends [notice] to the owner of [account]; answer
/// [SignInAnswer.nothing].
final class SignInNotifyStep extends SignInAccountStep {
  /// The notice.
  final SignInNotice notice;

  /// Sends [notice] about [account].
  const SignInNotifyStep(super.account, {required this.notice});
}

/// Tells the project the session of [account] opened with [method], and
/// answers it: the sign-in is over.
final class SignInSignedInStep extends SignInLastStep {
  /// The account.
  final String account;

  /// The method.
  final String method;

  /// The session of [account] opened.
  const SignInSignedInStep({required this.account, required this.method});
}

/// Spends the code presented; answer [SignInAnswer.token].
final class SignInSpendCodeStep extends SignInStep {
  /// Spends the code.
  const SignInSpendCodeStep();
}

/// Checks the ticket presented; answer [SignInAnswer.token].
final class SignInCheckTicketStep extends SignInStep {
  /// Checks the ticket.
  const SignInCheckTicketStep();
}

/// Reads [account]; answer [SignInAnswer.account].
final class SignInFindStep extends SignInAccountStep {
  /// Reads [account].
  const SignInFindStep(super.account);
}

/// Hands [account] to the person who proved its address, removing what it
/// gained before; answer [SignInAnswer.nothing].
final class SignInClaimStep extends SignInAccountStep {
  /// Hands [account] over.
  const SignInClaimStep(super.account);
}

/// Writes that the address of [contact] of [account] is proven; answer
/// [SignInAnswer.account], the row written, or null to keep the one read.
final class SignInMarkProvenStep extends SignInAccountStep {
  /// The contact.
  final SignInContact contact;

  /// Writes the proof of [contact].
  const SignInMarkProvenStep(super.account, {required this.contact});
}

/// Closes every session of [account]; answer [SignInAnswer.nothing].
final class SignInRevokeAllStep extends SignInAccountStep {
  /// Closes the sessions of [account].
  const SignInRevokeAllStep(super.account);
}

/// Asks whether the role admits a new account holding [address] of
/// [contact]; answer [SignInAnswer.reason].
final class SignInAdmitNewStep extends SignInStep {
  /// The contact.
  final SignInContact contact;

  /// The address the code proved.
  final String address;

  /// Asks the admission of a new account.
  const SignInAdmitNewStep({required this.contact, required this.address});
}

/// Creates the account the sign-up of the code left waiting, holding the
/// address of [contact] it proved: the sign-in is over.
final class SignInCreateStep extends SignInLastStep {
  /// The contact.
  final SignInContact contact;

  /// Creates the account.
  const SignInCreateStep(this.contact);
}

/// Checks the code of the authenticator app of [account], confirming the
/// app when [isEnrolling]; answer [SignInAnswer.whether].
final class SignInAppCodeStep extends SignInAccountStep {
  /// Whether the app is being enrolled.
  final bool isEnrolling;

  /// Checks the code of the app of [account].
  const SignInAppCodeStep(super.account, {required this.isEnrolling});
}

/// Spends the code as a recovery code of [account]; answer
/// [SignInAnswer.whether].
final class SignInRecoveryCodeStep extends SignInAccountStep {
  /// Spends a recovery code of [account].
  const SignInRecoveryCodeStep(super.account);
}

/// Removes the ticket; answer [SignInAnswer.whether], true when it removed
/// it.
final class SignInRemoveTicketStep extends SignInStep {
  /// Removes the ticket.
  const SignInRemoveTicketStep();
}

/// Makes new recovery codes for [account]; answer [SignInAnswer.nothing].
final class SignInNewRecoveryCodesStep extends SignInAccountStep {
  /// Makes new recovery codes.
  const SignInNewRecoveryCodesStep(super.account);
}

/// Issues a code of [purpose] for [address] of [contact], for [account] if
/// any, and sends it: the sign-in is over.
final class SignInSendCodeStep extends SignInLastStep {
  /// The contact.
  final SignInContact contact;

  /// The purpose of the code.
  final String purpose;

  /// The address.
  final String address;

  /// The account that holds it, if any.
  final String? account;

  /// Sends a code to [address].
  const SignInSendCodeStep({required this.contact, required this.purpose, required this.address, this.account});
}

/// No second factor is asked: the gate is over.
final class SignInPassStep extends SignInLastStep {
  /// No second factor.
  const SignInPassStep();
}

/// Refuses the sign-in for [denial], with [detail]: it is over.
final class SignInRefuseStep extends SignInLastStep {
  /// Why.
  final SignInDenial denial;

  /// The reason of a ban or of the role, if any.
  final String? detail;

  /// Refuses for [denial].
  const SignInRefuseStep({required this.denial, this.detail});
}

/// Refuses the sign-in as the last limiter decided: it is over.
final class SignInRefuseLimitedStep extends SignInLastStep {
  /// Refuses as limited.
  const SignInRefuseLimitedStep();
}

/// Issues the nonce of a sign-in through a provider: the sign-in is over.
final class SignInIssueNonceStep extends SignInLastStep {
  /// Issues the nonce.
  const SignInIssueNonceStep();
}

/// Checks the identity token presented; answer [SignInAnswer.identity], or
/// [SignInAnswer.unavailable].
final class SignInIdentifyStep extends SignInStep {
  /// Checks the identity token.
  const SignInIdentifyStep();
}

/// Spends the nonce presented; answer [SignInAnswer.whether], true when it
/// was spent.
final class SignInSpendNonceStep extends SignInStep {
  /// Spends the nonce.
  const SignInSpendNonceStep();
}

/// Trades Apple's authorization code for a grant; answer
/// [SignInAnswer.grant], or [SignInAnswer.unavailable].
final class SignInExchangeStep extends SignInStep {
  /// Trades the code.
  const SignInExchangeStep();
}

/// Reads the credential of [method] that names [subject] in the role;
/// answer [SignInAnswer.linked].
final class SignInLinkedStep extends SignInStep {
  /// The method.
  final String method;

  /// The identifier of the person at the provider.
  final String subject;

  /// Reads the credential of [subject].
  const SignInLinkedStep({required this.method, required this.subject});
}

/// Seals the grant again in the credential of [account]; answer
/// [SignInAnswer.nothing].
final class SignInResealStep extends SignInAccountStep {
  /// Seals the grant of [account] again.
  const SignInResealStep(super.account);
}

/// Links the identity to [account]; answer [SignInAnswer.whether], true
/// when the credential was written.
final class SignInLinkStep extends SignInAccountStep {
  /// Links the identity to [account].
  const SignInLinkStep(super.account);
}

/// Asks whether the role admits a new account holding [email], proven, or
/// no email; answer [SignInAnswer.reason].
final class SignInAdmitIdentityStep extends SignInStep {
  /// The email, normalized, or null.
  final String? email;

  /// Asks the admission of a new account.
  const SignInAdmitIdentityStep({this.email});
}

/// Creates the account just admitted, with its credential; answer
/// [SignInAnswer.whether], true when it was refused.
final class SignInCreateIdentityStep extends SignInStep {
  /// The email, normalized, or null.
  final String? email;

  /// Creates the account.
  const SignInCreateIdentityStep({this.email});
}

/// Revokes the grant; answer [SignInAnswer.nothing].
final class SignInDropStep extends SignInStep {
  /// Revokes the grant.
  const SignInDropStep();
}

/// Answers how the creation of the account ended: the sign-in is over.
final class SignInCreatedStep extends SignInLastStep {
  /// The creation ended.
  const SignInCreatedStep();
}

/// The project serves no passkey: the sign-in is over.
final class SignInUnservedStep extends SignInLastStep {
  /// No passkey is served.
  const SignInUnservedStep();
}

/// Issues the challenge of a sign-in by passkey and answers its options:
/// the sign-in is over.
final class SignInPasskeyChallengeStep extends SignInLastStep {
  /// Issues the challenge.
  const SignInPasskeyChallengeStep();
}

/// Spends [challenge], issued to this device for a sign-in by passkey;
/// answer [SignInAnswer.whether], true when it was spent.
final class SignInSpendChallengeStep extends SignInStep {
  /// The challenge the passkey signed.
  final String challenge;

  /// Spends [challenge].
  const SignInSpendChallengeStep(this.challenge);
}

/// Reads the passkey of [credential]; answer [SignInAnswer.passkey].
final class SignInFindPasskeyStep extends SignInStep {
  /// The identifier its authenticator chose, in base64url.
  final String credential;

  /// Reads the passkey of [credential].
  const SignInFindPasskeyStep(this.credential);
}

/// Records that [passkey] signed [signCount], in the statement that
/// compares it when [isCounted]: the count kept must be below it; answer
/// [SignInAnswer.whether], true when one passkey was written.
final class SignInUsePasskeyStep extends SignInStep {
  /// The identifier of the passkey.
  final String passkey;

  /// The count it signed.
  final int signCount;

  /// Whether the count kept must be below [signCount].
  final bool isCounted;

  /// Records the use of [passkey].
  const SignInUsePasskeyStep({required this.passkey, required this.signCount, required this.isCounted});
}

/// Tells that the counter of [passkey] of [account] went back, so a copy
/// of it may be in use; answer [SignInAnswer.nothing].
final class SignInCopiedPasskeyStep extends SignInStep {
  /// The account that holds the passkey.
  final String account;

  /// The identifier of the passkey.
  final String passkey;

  /// Tells of [passkey].
  const SignInCopiedPasskeyStep({required this.account, required this.passkey});
}

/// Asks whether the role admits a new account holding [address], not
/// proven yet; answer [SignInAnswer.reason].
final class SignInAdmitSignUpStep extends SignInStep {
  /// The address, normalized.
  final String address;

  /// Asks the admission of a new account holding [address].
  const SignInAdmitSignUpStep(this.address);
}

/// Asks whether the role refuses the password as leaked; answer
/// [SignInAnswer.whether].
final class SignInBreachedStep extends SignInStep {
  /// Asks whether the password leaked.
  const SignInBreachedStep();
}

/// Hashes the password; answer [SignInAnswer.nothing].
final class SignInHashStep extends SignInStep {
  /// Hashes the password.
  const SignInHashStep();
}

/// Keeps the hash and the fields in the code to send; answer
/// [SignInAnswer.whether], false when the fields cannot wait.
final class SignInKeepFieldsStep extends SignInStep {
  /// Keeps the hash and the fields.
  const SignInKeepFieldsStep();
}

/// Answers a challenge that names no code: the sign-in is over.
final class SignInDecoyStep extends SignInLastStep {
  /// Answers a decoy.
  const SignInDecoyStep();
}

/// Creates the account with the hash, its session and the rows of the
/// project; answer [SignInAnswer.whether], true when it is signed in.
final class SignInCreatePasswordStep extends SignInStep {
  /// Creates the account.
  const SignInCreatePasswordStep();
}

/// Sends the link that proves the email of the new account; answer
/// [SignInAnswer.nothing].
final class SignInProveEmailStep extends SignInStep {
  /// Sends the proof of the email.
  const SignInProveEmailStep();
}

/// Answers how the creation of the account ended: the sign-in is over.
final class SignInSignedUpStep extends SignInLastStep {
  /// The creation ended.
  const SignInSignedUpStep();
}

/// One sign-in, step by step, in the kit.
///
/// Each [next] takes the answer to the last step and gives the next one,
/// until a step that [SignInStep.isLast]; [close] frees it in the kit,
/// which a collection of the object also does.
final class SignInSteps {
  /// The handle of the sign-in in the kit.
  final int _handle;

  /// Whether [close] ran.
  bool _isClosed = false;

  /// A sign-in to [role] from [entry].
  factory SignInSteps({required SignInRole role, required SignInEntry entry}) => SignInSteps._(
    kitCall(
      op: _Op.open,
      write: (arguments) {
        arguments
          ..text(role.name)
          ..u8(role.isMfaRequired ? 1 : 0)
          ..u8(role.isChallengingNewDevices ? 1 : 0)
          ..u8(role.isCodeSendable ? 1 : 0);
        entry._write(arguments);
      },
    ).u64(),
  );

  SignInSteps._(this._handle) {
    kitHandles.attach(this, _handle, detach: this);
  }

  /// Takes [answer] to the last step and gives the next one.
  ///
  /// Throws a `KitFailure` when the answer is not one the last step asks
  /// for, or when the sign-in is over, and a [StateError] once closed.
  SignInStep next(SignInAnswer answer) {
    if (_isClosed) throw StateError('The sign-in is closed.');
    final step = kitCall(
      op: _Op.next,
      write: (arguments) {
        arguments.u64(_handle);
        answer._write(arguments);
      },
    );
    return _step(step);
  }

  /// Frees the sign-in in the kit; a second call does nothing.
  void close() {
    if (_isClosed) return;
    _isClosed = true;
    kitHandles.detach(this);
    kitRelease(_handle);
  }
}

/// The step [step] holds.
SignInStep _step(KitReader step) => switch (step.u8()) {
  0 => SignInLimitStep(limit: SignInLimit.values[step.u8()], bucket: step.optionalText()),
  1 => SignInLimitCodeStep(contact: SignInContact.values[step.u8()], address: step.text()),
  2 => SignInRefundStep(limit: SignInLimit.values[step.u8()], bucket: step.text()),
  3 => SignInHolderStep(contact: SignInContact.values[step.u8()], address: step.text()),
  4 => SignInCredentialStep(step.text()),
  5 => SignInVerifyStep(isDecoy: step.boolean()),
  6 => const SignInRehashStep(),
  7 => SignInBanStep(step.text()),
  8 => SignInAdmissionStep(step.text()),
  9 => SignInFactorEnabledStep(step.text()),
  10 => SignInRequireMfaStep(account: step.text(), method: step.text()),
  11 => SignInEnrollMfaStep(account: step.text(), method: step.text()),
  12 => SignInStandingStep(step.text()),
  13 => SignInChallengeDeviceStep(account: step.text(), email: step.text()),
  14 => SignInOpenStep(step.text()),
  15 => SignInRereadStep(step.text()),
  16 => const SignInRevokeStep(),
  17 => SignInNotifyStep(step.text(), notice: SignInNotice.values[step.u8()]),
  18 => SignInSignedInStep(account: step.text(), method: step.text()),
  19 => const SignInSpendCodeStep(),
  20 => const SignInCheckTicketStep(),
  21 => SignInFindStep(step.text()),
  22 => SignInClaimStep(step.text()),
  23 => SignInMarkProvenStep(step.text(), contact: SignInContact.values[step.u8()]),
  24 => SignInRevokeAllStep(step.text()),
  25 => SignInAdmitNewStep(contact: SignInContact.values[step.u8()], address: step.text()),
  26 => SignInCreateStep(SignInContact.values[step.u8()]),
  27 => SignInAppCodeStep(step.text(), isEnrolling: step.boolean()),
  28 => SignInRecoveryCodeStep(step.text()),
  29 => const SignInRemoveTicketStep(),
  30 => SignInNewRecoveryCodesStep(step.text()),
  31 => SignInSendCodeStep(
    contact: SignInContact.values[step.u8()],
    purpose: step.text(),
    address: step.text(),
    account: step.optionalText(),
  ),
  32 => const SignInPassStep(),
  33 => SignInRefuseStep(denial: SignInDenial.values[step.u8()], detail: step.optionalText()),
  34 => const SignInRefuseLimitedStep(),
  35 => const SignInIssueNonceStep(),
  36 => const SignInIdentifyStep(),
  37 => const SignInSpendNonceStep(),
  38 => const SignInExchangeStep(),
  39 => SignInLinkedStep(method: step.text(), subject: step.text()),
  40 => SignInResealStep(step.text()),
  41 => SignInLinkStep(step.text()),
  42 => SignInAdmitIdentityStep(email: step.optionalText()),
  43 => SignInCreateIdentityStep(email: step.optionalText()),
  44 => const SignInDropStep(),
  45 => const SignInCreatedStep(),
  46 => const SignInUnservedStep(),
  47 => const SignInPasskeyChallengeStep(),
  48 => SignInSpendChallengeStep(step.text()),
  49 => SignInFindPasskeyStep(step.text()),
  50 => SignInUsePasskeyStep(passkey: step.text(), signCount: step.u32(), isCounted: step.boolean()),
  51 => SignInCopiedPasskeyStep(account: step.text(), passkey: step.text()),
  52 => SignInAdmitSignUpStep(step.text()),
  53 => const SignInBreachedStep(),
  54 => const SignInHashStep(),
  55 => const SignInKeepFieldsStep(),
  57 => const SignInDecoyStep(),
  58 => const SignInCreatePasswordStep(),
  59 => const SignInProveEmailStep(),
  60 => const SignInSignedUpStep(),
  final code => throw StateError('No step of a sign-in is $code.'),
};
