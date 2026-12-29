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
/// The order of the checks of a change of an account, as the kit decides
/// it, the same in every language: the caller and its session, the account
/// of the session, then what the change asks before it acts (a session
/// whose owner proved who they are a moment ago, the limiters, the current
/// password, a link or a code), and what is written, closed and told once
/// it holds.
///
/// The changes are those of the authenticator app, of the password (change,
/// set, reset and its request), the reauthentication of a session, the
/// email and the phone, the proof of an email, the deletion, the move to
/// another role and the ban of an account, and the passkeys. The
/// host keeps its tables, its limiters, its tokens, its hasher and its
/// messages; at each [ChangeStep] it does what the step says and answers
/// with a [ChangeAnswer], until a step that ends the change
/// ([ChangeStep.isLast]).
///
/// ```dart
/// final steps = ChangeSteps(
///   entry: ChangeEntry.removeApp,
///   role: 'user',
///   caller: const ChangeCaller(account: 'acc', role: 'user', session: 'ses'),
/// );
/// try {
///   var step = steps.next(const ChangeAnswer.nothing()); // ChangeAliveStep
///   step = steps.next(const ChangeAnswer.whether(isTrue: false)); // ChangeRefuseStep
/// } finally {
///   steps.close();
/// }
/// ```
library;

import 'package:fiber_backend_services/src/engine/kit/call/call.dart';
import 'package:fiber_backend_services/src/engine/kit/call/codec.dart';
import 'package:meta/meta.dart';

/// The numbers of the operations of a change.
abstract final class _Op {
  /// Opens a change, answering its handle.
  static const int open = 0x2B01;

  /// Gives the answer to the last step and takes the next one.
  static const int next = 0x2B02;

  /// Judges the length of a password.
  static const int passwordAcceptable = 0x2B03;

  /// Judges whether a ban holds.
  static const int banHolding = 0x2B04;
}

/// Whether [password] is long enough and not too long for a password: 8 to
/// 128 UTF-16 code units, as [String.length] counts them.
///
/// ```dart
/// isAcceptablePassword('eight888'); // true
/// isAcceptablePassword('short'); // false
/// ```
bool isAcceptablePassword(String password) =>
    kitCall(op: _Op.passwordAcceptable, write: (arguments) => arguments.text(password)).boolean();

/// Whether a ban that ends [until], or never when null, still holds at
/// [now]: until its end, excluded.
///
/// ```dart
/// isBanHolding(now: DateTime.now(), until: null); // true
/// isBanHolding(now: DateTime.now(), until: DateTime(2000)); // false
/// ```
bool isBanHolding({required DateTime now, required DateTime? until}) => kitCall(
  op: _Op.banHolding,
  write: (arguments) {
    arguments.i64(now.microsecondsSinceEpoch);
    if (until == null) {
      arguments.u8(0);
    } else {
      arguments
        ..u8(1)
        ..i64(until.microsecondsSinceEpoch);
    }
  },
).boolean();

/// What a change does.
enum ChangeEntry {
  /// Starts an authenticator app.
  enrollApp,

  /// Confirms the app started with its first code.
  confirmApp,

  /// Removes the app and its recovery codes.
  removeApp,

  /// Replaces the recovery codes of the app.
  newRecoveryCodes,

  /// Changes the password, given the current one, to the text of the
  /// change.
  changePassword,

  /// Sets the password to the text of the change, from a recent session.
  setPassword,

  /// Sets the password to the text of the change with a link sent to the
  /// email of the account; no caller.
  resetPassword,

  /// Sends a link that resets the password to the account of the email
  /// typed as the text of the change, if any; no caller.
  requestReset,

  /// Proves the owner of the session again with its password.
  reauthenticate,

  /// Sends a code that proves the owner of the session again.
  sendReauthenticationCode,

  /// Proves the owner of the session again with the code sent.
  confirmReauthentication,

  /// Sends a code to the new address of the contact of the change, its
  /// text, or null when the role does not take it.
  requestContactChange,

  /// Writes the new address with the code sent to it.
  confirmContactChange,

  /// Deletes the account of the caller.
  deleteAccount,

  /// Deletes the account of the change and what it holds; no caller.
  purgeAccount,

  /// Sends a link that proves the email of the account of the change; no
  /// caller.
  sendEmailProof,

  /// Proves an email with the link presented; no caller.
  spendEmailProof,

  /// Moves the account of the change to the role of the change; no caller.
  moveToRole,

  /// Bans the account of the change; no caller.
  banAccount,

  /// Starts the registration of a passkey.
  passkeyOptions,

  /// Registers the passkey presented.
  registerPasskey,

  /// Removes a passkey.
  removePasskey,
}

/// A limiter a step counts on.
enum ChangeLimit {
  /// The wrong second factors of one account.
  secondFactor,

  /// The sign-ins of one caller.
  signInCaller,

  /// The wrong current passwords of one account.
  passwordChange,

  /// The requests of a reset of one caller.
  resetCaller,

  /// The requests of a reset aimed at one address.
  resetTarget,

  /// The codes sent by email for one caller.
  emailCodeCaller,

  /// The codes sent by email to one address.
  emailCodeTarget,

  /// The codes sent by SMS for one caller.
  phoneCodeCaller,

  /// The codes sent by SMS to one number.
  phoneCodeTarget,

  /// The SMS of the role in the hour.
  smsBudget,

  /// The codes sent for one account.
  codeSent,

  /// The changes of an address of one account.
  contactChange,

  /// The links that prove the email of one account.
  emailVerification,

  /// The passkeys registered by one account.
  passkeyRegistration,
}

/// Where a code or a link is sent.
enum ChangeContact {
  /// By email.
  email,

  /// By SMS.
  phone,
}

/// A notice sent to the owner of an account.
enum ChangeNotice {
  /// An authenticator app was confirmed.
  mfaEnabled,

  /// The authenticator app was removed.
  mfaDisabled,

  /// The password changed.
  passwordChanged,

  /// The email changed.
  emailChanged,

  /// The phone changed.
  phoneChanged,

  /// A passkey was added.
  passkeyAdded,

  /// A passkey was removed.
  passkeyRemoved,
}

/// What the project is told of.
enum ChangeEvent {
  /// The password changed.
  passwordChanged,

  /// An address changed.
  contactChanged,

  /// The account was deleted.
  deleted,

  /// The account moved to another role.
  roleChanged,

  /// The account was banned.
  banned,
}

/// How a move to another role went, for [ChangeMoveRoleStep].
enum ChangeMove {
  /// The account and its credentials are of the new role.
  done,

  /// An account of the new role already holds one of its addresses or
  /// credentials.
  taken,

  /// The account left its role in between.
  gone,
}

/// How the credential of a passkey opened, for [ChangeOpenPasskeyStep].
enum ChangePasskeyOpening {
  /// Signed by the challenge it names.
  signed,

  /// The name given to the passkey is not one.
  invalidName,

  /// The server serves no passkey.
  unserved,

  /// It does not open.
  unsigned,
}

/// Why the kit refuses a change.
enum ChangeDenial {
  /// The session must prove its owner again first.
  reauthenticationRequired,

  /// The caller, the session, the code or the link does not hold.
  invalidCredentials,

  /// The change does not apply to the account.
  invalidInput,

  /// The change cannot be made now.
  unavailable,

  /// The password is a leaked one.
  breachedPassword,
}

/// The caller of a request, as its credentials named it.
@immutable
final class ChangeCaller {
  /// The account it names.
  final String account;

  /// The role it names.
  final String role;

  /// The session it holds, if any.
  final String? session;

  /// The caller naming [account] of [role], holding [session] if any.
  const ChangeCaller({required this.account, required this.role, required this.session});
}

/// An account, as the host read it.
@immutable
final class ChangeAccount {
  /// Its identifier.
  final String id;

  /// Its role.
  final String role;

  /// Its email, if any.
  final String? email;

  /// Its phone, if any.
  final String? phone;

  /// Whether its email was proven.
  final bool isEmailVerified;

  /// The account [id] of [role], with its [email] and [phone] if any.
  const ChangeAccount({
    required this.id,
    required this.role,
    required this.email,
    required this.phone,
    required this.isEmailVerified,
  });
}

/// A token spent, as the store accepted it.
@immutable
final class ChangeToken {
  /// The account it was issued for, if any.
  final String? account;

  /// The address it was sent to.
  final String target;

  /// The token sent to [target], issued for [account] if any.
  const ChangeToken({required this.account, required this.target});
}

/// One change, step by step, in the kit.
///
/// Each [next] takes the answer to the last step and gives the next one,
/// until a step that [ChangeStep.isLast]; [close] frees it in the kit,
/// which a collection of the object also does.
final class ChangeSteps {
  /// The entries that start without a caller.
  static const List<ChangeEntry> _withoutCaller = [
    ChangeEntry.resetPassword,
    ChangeEntry.requestReset,
    ChangeEntry.purgeAccount,
    ChangeEntry.sendEmailProof,
    ChangeEntry.spendEmailProof,
    ChangeEntry.moveToRole,
    ChangeEntry.banAccount,
  ];

  /// The entries about an account named without a caller.
  static const List<ChangeEntry> _aboutAccount = [
    ChangeEntry.purgeAccount,
    ChangeEntry.sendEmailProof,
    ChangeEntry.moveToRole,
    ChangeEntry.banAccount,
  ];

  /// The handle of the change in the kit.
  final int _handle;

  /// Whether [close] ran.
  bool _isClosed = false;

  /// A change in [role] from [entry], by [caller] for the entries that
  /// have one; [text] is the new password, the email typed for a request
  /// of a reset, or the new address of a change of [contact]; [account] is
  /// the account of the entries without a caller that are about one.
  factory ChangeSteps({
    required ChangeEntry entry,
    required String role,
    ChangeCaller? caller,
    String? text,
    ChangeContact? contact,
    String? account,
  }) => ChangeSteps._(
    kitCall(
      op: _Op.open,
      write: (arguments) {
        arguments
          ..text(role)
          ..u8(entry.index);
        if (!_withoutCaller.contains(entry)) {
          final who = caller ?? (throw ArgumentError.notNull('caller'));
          arguments
            ..text(who.account)
            ..text(who.role)
            ..optionalText(who.session);
        }
        if (entry.index >= ChangeEntry.changePassword.index && entry.index <= ChangeEntry.requestReset.index) {
          arguments.text(text ?? (throw ArgumentError.notNull('text')));
        }
        if (entry == ChangeEntry.requestContactChange || entry == ChangeEntry.confirmContactChange) {
          arguments.u8((contact ?? (throw ArgumentError.notNull('contact'))).index);
        }
        if (entry == ChangeEntry.requestContactChange) arguments.optionalText(text);
        if (_aboutAccount.contains(entry)) arguments.text(account ?? (throw ArgumentError.notNull('account')));
      },
    ).u64(),
  );

  ChangeSteps._(this._handle) {
    kitHandles.attach(this, _handle, detach: this);
  }

  /// Gives [answer] to the last step, [ChangeAnswer.nothing] the first
  /// time, and answers the next step.
  ///
  /// Throws a `KitFailure` when [answer] does not answer the last step or
  /// when the change is over, and a [StateError] once closed.
  ChangeStep next(ChangeAnswer answer) {
    if (_isClosed) throw StateError('The change is closed.');
    final step = kitCall(
      op: _Op.next,
      write: (arguments) {
        arguments.u64(_handle);
        answer._write(arguments);
      },
    );
    return _step(step);
  }

  /// Frees the change in the kit; a second call does nothing.
  void close() {
    if (_isClosed) return;
    _isClosed = true;
    kitHandles.detach(this);
    kitRelease(_handle);
  }
}

/// What the host answers to the last step.
@immutable
final class ChangeAnswer {
  /// The kind of answer.
  final int _code;

  /// The yes or no.
  final bool _isTrue;

  /// The account read.
  final ChangeAccount? _account;

  /// The text read.
  final String? _text;

  /// The token spent.
  final ChangeToken? _token;

  /// The value chosen.
  final int _choice;

  /// Nothing to say: the first call, and after the steps that only act.
  const ChangeAnswer.nothing() : this._(code: 0);

  /// Yes when [isTrue], no otherwise.
  const ChangeAnswer.whether({required bool isTrue}) : this._(code: 1, isTrue: isTrue);

  /// The account read, or null when there is none.
  const ChangeAnswer.account(ChangeAccount? account) : this._(code: 2, account: account);

  /// The text read, or null when there is none.
  const ChangeAnswer.text(String? text) : this._(code: 3, text: text);

  /// The token spent, or null when it does not hold.
  const ChangeAnswer.token(ChangeToken? token) : this._(code: 4, token: token);

  /// How the move to another role went.
  ChangeAnswer.moved(ChangeMove move) : this._(code: 5, choice: move.index);

  /// How the credential of a passkey opened.
  ChangeAnswer.passkeyChecked(ChangePasskeyOpening opening) : this._(code: 5, choice: opening.index);

  const ChangeAnswer._({
    required this._code,
    this._isTrue = false,
    this._account,
    this._text,
    this._token,
    this._choice = 0,
  });

  /// Writes the answer after the handle.
  void _write(KitWriter arguments) {
    arguments.u8(_code);
    switch (_code) {
      case 1:
        arguments.u8(_isTrue ? 1 : 0);
      case 2:
        final account = _account;
        if (account == null) {
          arguments.u8(0);
        } else {
          arguments
            ..u8(1)
            ..text(account.id)
            ..text(account.role)
            ..optionalText(account.email)
            ..optionalText(account.phone)
            ..u8(account.isEmailVerified ? 1 : 0);
        }
      case 3:
        arguments.optionalText(_text);
      case 4:
        final token = _token;
        if (token == null) {
          arguments.u8(0);
        } else {
          arguments
            ..u8(1)
            ..optionalText(token.account)
            ..text(token.target);
        }
      case 5:
        arguments.u8(_choice);
    }
  }
}

/// What the host does next.
sealed class ChangeStep {
  const ChangeStep();

  /// Whether the change is over once this step is done.
  bool get isLast => false;
}

/// A step that ends the change.
sealed class ChangeLastStep extends ChangeStep {
  const ChangeLastStep();

  @override
  bool get isLast => true;
}

/// A step about one [account].
sealed class ChangeAccountStep extends ChangeStep {
  /// The account.
  final String account;

  const ChangeAccountStep(this.account);
}

/// Asks whether [session] is alive: answer [ChangeAnswer.whether].
final class ChangeAliveStep extends ChangeStep {
  /// The session.
  final String session;

  /// Asks about [session].
  const ChangeAliveStep(this.session);
}

/// Reads the account: answer [ChangeAnswer.account].
final class ChangeFindStep extends ChangeAccountStep {
  /// Reads [account].
  const ChangeFindStep(super.account);
}

/// Asks whether the owner of [session] of [account] proved who they are a
/// moment ago: answer [ChangeAnswer.whether].
final class ChangeRecentStep extends ChangeStep {
  /// The session.
  final String session;

  /// The account.
  final String account;

  /// Asks about [session] of [account].
  const ChangeRecentStep({required this.session, required this.account});
}

/// Asks whether the account has a confirmed authenticator app: answer
/// [ChangeAnswer.whether].
final class ChangeFactorEnabledStep extends ChangeAccountStep {
  /// Asks about [account].
  const ChangeFactorEnabledStep(super.account);
}

/// Counts on [limit] for [bucket], or for the address of the caller when
/// it is null: answer [ChangeAnswer.whether], true when it refuses.
final class ChangeLimitStep extends ChangeStep {
  /// The limiter.
  final ChangeLimit limit;

  /// The bucket, or null for the address of the caller.
  final String? bucket;

  /// Counts on [limit].
  const ChangeLimitStep({required this.limit, required this.bucket});
}

/// Checks the code presented against the app of the account that is not
/// confirmed yet, confirming it when it holds: answer
/// [ChangeAnswer.whether].
final class ChangeAppCodeStep extends ChangeAccountStep {
  /// Checks the code for [account].
  const ChangeAppCodeStep(super.account);
}

/// Gives back the attempt counted on [limit] for [bucket]: answer
/// [ChangeAnswer.nothing].
final class ChangeRefundStep extends ChangeStep {
  /// The limiter.
  final ChangeLimit limit;

  /// The bucket, or null for the address of the caller.
  final String? bucket;

  /// Gives back an attempt on [limit].
  const ChangeRefundStep({required this.limit, required this.bucket});
}

/// Makes new recovery codes for the account and keeps them for the end:
/// answer [ChangeAnswer.nothing].
final class ChangeNewRecoveryCodesStep extends ChangeAccountStep {
  /// Makes the codes of [account].
  const ChangeNewRecoveryCodesStep(super.account);
}

/// Removes the app and the recovery codes of the account: answer
/// [ChangeAnswer.nothing].
final class ChangeRemoveFactorsStep extends ChangeAccountStep {
  /// Removes the factors of [account].
  const ChangeRemoveFactorsStep(super.account);
}

/// Sends [notice] to the owner of the account: answer
/// [ChangeAnswer.nothing], also when it could not be sent, which the host
/// logs, since the change is written.
final class ChangeNotifyStep extends ChangeAccountStep {
  /// The notice.
  final ChangeNotice notice;

  /// Sends [notice] to the owner of [account].
  const ChangeNotifyStep(super.account, {required this.notice});
}

/// Reads the hash of the password of the account: answer
/// [ChangeAnswer.text], null when it has none.
final class ChangeStoredPasswordStep extends ChangeAccountStep {
  /// Reads the hash of [account].
  const ChangeStoredPasswordStep(super.account);
}

/// Checks the password presented against [hash]: answer
/// [ChangeAnswer.whether].
final class ChangeVerifyPasswordStep extends ChangeStep {
  /// The hash read.
  final String hash;

  /// Checks against [hash].
  const ChangeVerifyPasswordStep(this.hash);
}

/// Checks the password presented against nothing, for the time it takes:
/// answer [ChangeAnswer.nothing].
final class ChangeVerifyNothingStep extends ChangeStep {
  /// Checks against nothing.
  const ChangeVerifyNothingStep();
}

/// Asks whether the new password is a leaked one the role refuses: answer
/// [ChangeAnswer.whether].
final class ChangeBreachedStep extends ChangeStep {
  /// Asks about the new password.
  const ChangeBreachedStep();
}

/// Hashes the new password and keeps the hash: answer
/// [ChangeAnswer.nothing].
final class ChangeHashPasswordStep extends ChangeStep {
  /// Hashes the new password.
  const ChangeHashPasswordStep();
}

/// Writes the hash kept as the password of the account: answer
/// [ChangeAnswer.nothing].
final class ChangeStorePasswordStep extends ChangeAccountStep {
  /// Writes the password of [account].
  const ChangeStorePasswordStep(super.account);
}

/// Takes the account back from whoever made it before its email was
/// proven: answer [ChangeAnswer.nothing].
final class ChangeClaimStep extends ChangeAccountStep {
  /// Claims [account].
  const ChangeClaimStep(super.account);
}

/// Writes that the email of the account is proven, keeping the time it
/// already was: answer [ChangeAnswer.nothing].
final class ChangeProveEmailStep extends ChangeAccountStep {
  /// Proves the email of [account].
  const ChangeProveEmailStep(super.account);
}

/// Closes the sessions of the account but [keep]: answer
/// [ChangeAnswer.nothing].
final class ChangeRevokeSessionsStep extends ChangeAccountStep {
  /// The session that stays open, if any.
  final String? keep;

  /// Closes the sessions of [account] but [keep].
  const ChangeRevokeSessionsStep(super.account, {required this.keep});
}

/// Removes the pending tokens of the account of [purposes]: answer
/// [ChangeAnswer.nothing].
final class ChangeRevokeTokensStep extends ChangeAccountStep {
  /// The purposes, by the names the rows keep.
  final List<String> purposes;

  /// Removes the tokens of [account] of [purposes].
  const ChangeRevokeTokensStep(super.account, {required this.purposes});
}

/// Tells the project of [event] of the account of [role], made by
/// [method], from [previous] when the role changed: answer
/// [ChangeAnswer.nothing].
final class ChangeTellStep extends ChangeAccountStep {
  /// The role of the account.
  final String role;

  /// What happened.
  final ChangeEvent event;

  /// How.
  final String method;

  /// The role it left, when it moved.
  final String? previous;

  /// Tells [event] of [account].
  const ChangeTellStep(
    super.account, {
    required this.role,
    required this.event,
    required this.method,
    required this.previous,
  });
}

/// Spends the link presented for [purpose]: answer [ChangeAnswer.token].
final class ChangeSpendLinkStep extends ChangeStep {
  /// The purpose.
  final String purpose;

  /// Spends the link for [purpose].
  const ChangeSpendLinkStep(this.purpose);
}

/// Spends the code presented for its challenge, for [purpose], issued to
/// [session]: answer [ChangeAnswer.token].
final class ChangeSpendCodeStep extends ChangeStep {
  /// The purpose.
  final String purpose;

  /// The session the code was sent for.
  final String session;

  /// Spends the code for [purpose] of [session].
  const ChangeSpendCodeStep({required this.purpose, required this.session});
}

/// Writes that the owner of [session] proved who they are now: answer
/// [ChangeAnswer.nothing].
final class ChangeReauthenticatedStep extends ChangeStep {
  /// The session.
  final String session;

  /// Writes [session] reauthenticated.
  const ChangeReauthenticatedStep(this.session);
}

/// Reads the account of the role whose [contact] is [address]: answer
/// [ChangeAnswer.account].
final class ChangeHolderStep extends ChangeStep {
  /// The kind of address.
  final ChangeContact contact;

  /// The address.
  final String address;

  /// Reads the holder of [address].
  const ChangeHolderStep({required this.contact, required this.address});
}

/// Sends [address] a link of [purpose] for the account, in the background,
/// when the mail of the purpose is open: answer [ChangeAnswer.nothing].
final class ChangeSendLinkStep extends ChangeAccountStep {
  /// The purpose.
  final String purpose;

  /// The email.
  final String address;

  /// Sends a link of [purpose] for [account] to [address].
  const ChangeSendLinkStep(super.account, {required this.purpose, required this.address});
}

/// Starts an app for [account] and answers its secret and address: the
/// change is over.
final class ChangeStartAppStep extends ChangeLastStep {
  /// The account.
  final String account;

  /// Starts an app for [account].
  const ChangeStartAppStep(this.account);
}

/// Answers the recovery codes made: the change is over.
final class ChangeIssueCodesStep extends ChangeLastStep {
  /// Answers the codes.
  const ChangeIssueCodesStep();
}

/// Answers that the change is made: it is over.
final class ChangeChangedStep extends ChangeLastStep {
  /// Answers the change made.
  const ChangeChangedStep();
}

/// Refuses the change for [denial]: it is over.
final class ChangeRefuseStep extends ChangeLastStep {
  /// Why.
  final ChangeDenial denial;

  /// Refuses for [denial].
  const ChangeRefuseStep(this.denial);
}

/// Refuses the change as the last limiter decided: it is over.
final class ChangeRefuseLimitedStep extends ChangeLastStep {
  /// Refuses as limited.
  const ChangeRefuseLimitedStep();
}

/// Issues a code of [purpose] for [account], for [session], sends it to
/// [address] by [contact] and answers its challenge: the change is over.
final class ChangeSendCodeStep extends ChangeLastStep {
  /// The account.
  final String account;

  /// How it is sent.
  final ChangeContact contact;

  /// The purpose.
  final String purpose;

  /// The address.
  final String address;

  /// The session it proves.
  final String session;

  /// Sends a code of [purpose] for [account].
  const ChangeSendCodeStep({
    required this.account,
    required this.contact,
    required this.purpose,
    required this.address,
    required this.session,
  });
}

/// Answers what the last limiter decided, as it decided it: the change is
/// over.
final class ChangeAnswerLimitStep extends ChangeLastStep {
  /// Answers the decision of the limiter.
  const ChangeAnswerLimitStep();
}

/// Answers that the request is taken, the same whatever came of it: the
/// change is over.
final class ChangeAcceptedStep extends ChangeLastStep {
  /// Answers the request taken.
  const ChangeAcceptedStep();
}

/// Writes [address] as the proven [contact] of the account: answer
/// [ChangeAnswer.whether], no when the table refuses it.
final class ChangeReplaceContactStep extends ChangeAccountStep {
  /// Which address.
  final ChangeContact contact;

  /// The address.
  final String address;

  /// Writes [address] for [account].
  const ChangeReplaceContactStep(super.account, {required this.contact, required this.address});
}

/// Deletes the account and what it holds: answer [ChangeAnswer.nothing].
final class ChangePurgeStep extends ChangeAccountStep {
  /// Purges [account].
  const ChangePurgeStep(super.account);
}

/// Reads whether the account signs in with Apple, and keeps its
/// authorization for [ChangeRevokeAppleStep]: answer [ChangeAnswer.whether].
final class ChangeAppleCredentialStep extends ChangeAccountStep {
  /// Reads the Apple credential of [account].
  const ChangeAppleCredentialStep(super.account);
}

/// Deletes the row of the account: answer [ChangeAnswer.whether], no when
/// no row went.
final class ChangeDeleteRowStep extends ChangeAccountStep {
  /// Deletes the row of [account].
  const ChangeDeleteRowStep(super.account);
}

/// Revokes the Apple authorization kept, or logs that none can be: answer
/// [ChangeAnswer.nothing].
final class ChangeRevokeAppleStep extends ChangeAccountStep {
  /// Revokes the authorization of [account].
  const ChangeRevokeAppleStep(super.account);
}

/// Asks whether the mail of [purpose] is open: answer
/// [ChangeAnswer.whether].
final class ChangeCanSendStep extends ChangeStep {
  /// The purpose.
  final String purpose;

  /// Asks for [purpose].
  const ChangeCanSendStep(this.purpose);
}

/// Asks whether [role] is open: answer [ChangeAnswer.whether].
final class ChangeRoleOpenStep extends ChangeStep {
  /// The role.
  final String role;

  /// Asks for [role].
  const ChangeRoleOpenStep(this.role);
}

/// Issues a link that proves [address] for the account and sends it: the
/// change is over, and the host answers whether it went.
final class ChangeSendProofStep extends ChangeLastStep {
  /// The account.
  final String account;

  /// The email.
  final String address;

  /// Sends a proof of [address] for [account].
  const ChangeSendProofStep({required this.account, required this.address});
}

/// Proves [address] of the account, if it still has it: answer
/// [ChangeAnswer.whether].
final class ChangeProveAddressStep extends ChangeAccountStep {
  /// The email.
  final String address;

  /// Proves [address] of [account].
  const ChangeProveAddressStep(super.account, {required this.address});
}

/// In one transaction, moves the account and its credentials from [from]
/// to [to], ends its tokens of [purposes] and closes its sessions: answer
/// [ChangeAnswer.moved].
final class ChangeMoveRoleStep extends ChangeAccountStep {
  /// Its role.
  final String from;

  /// The new role.
  final String to;

  /// The purposes, by the names the rows keep.
  final List<String> purposes;

  /// Moves [account] from [from] to [to].
  const ChangeMoveRoleStep(super.account, {required this.from, required this.to, required this.purposes});
}

/// Writes the ban of the account: answer [ChangeAnswer.whether], no when
/// the table refuses it.
final class ChangeWriteBanStep extends ChangeAccountStep {
  /// Writes the ban of [account].
  const ChangeWriteBanStep(super.account);
}

/// Fails unless the server serves passkeys: answer [ChangeAnswer.nothing].
final class ChangePasskeyServedStep extends ChangeStep {
  /// Checks that passkeys are served.
  const ChangePasskeyServedStep();
}

/// Issues a challenge that registers a passkey for the account, for
/// [session], and answers the options of its creation: the change is over.
final class ChangePasskeyChallengeStep extends ChangeLastStep {
  /// The account.
  final String account;

  /// The session.
  final String session;

  /// Issues a challenge for [account].
  const ChangePasskeyChallengeStep({required this.account, required this.session});
}

/// Opens the credential presented: answer [ChangeAnswer.passkeyChecked].
final class ChangeOpenPasskeyStep extends ChangeStep {
  /// Opens the credential.
  const ChangeOpenPasskeyStep();
}

/// Fails: the server serves no passkey. The change is over.
final class ChangeUnservedStep extends ChangeLastStep {
  /// Fails as unserved.
  const ChangeUnservedStep();
}

/// Spends the challenge the credential names, for [purpose], issued to
/// [session]: answer [ChangeAnswer.token].
final class ChangeSpendChallengeStep extends ChangeStep {
  /// The purpose.
  final String purpose;

  /// The session.
  final String session;

  /// Spends the challenge for [purpose] of [session].
  const ChangeSpendChallengeStep({required this.purpose, required this.session});
}

/// Checks the credential for the account, its challenge issued for
/// [tokenAccount]: answer [ChangeAnswer.whether].
final class ChangeCheckPasskeyStep extends ChangeAccountStep {
  /// The account the challenge was issued for, if it held.
  final String? tokenAccount;

  /// Checks the credential for [account].
  const ChangeCheckPasskeyStep(super.account, {required this.tokenAccount});
}

/// Adds the passkey checked to the account: answer [ChangeAnswer.whether],
/// no when the table refuses it.
final class ChangeAddPasskeyStep extends ChangeAccountStep {
  /// Adds the passkey to [account].
  const ChangeAddPasskeyStep(super.account);
}

/// Removes the passkey named from the account: answer
/// [ChangeAnswer.whether], no when it names none of its passkeys.
final class ChangeRemovePasskeyStep extends ChangeAccountStep {
  /// Removes a passkey of [account].
  const ChangeRemovePasskeyStep(super.account);
}

/// Reads the step the kit wrote.
ChangeStep _step(KitReader step) => switch (step.u8()) {
  0 => ChangeAliveStep(step.text()),
  1 => ChangeFindStep(step.text()),
  2 => ChangeRecentStep(session: step.text(), account: step.text()),
  3 => ChangeFactorEnabledStep(step.text()),
  4 => ChangeLimitStep(limit: ChangeLimit.values[step.u8()], bucket: step.optionalText()),
  5 => ChangeAppCodeStep(step.text()),
  6 => ChangeRefundStep(limit: ChangeLimit.values[step.u8()], bucket: step.optionalText()),
  7 => ChangeNewRecoveryCodesStep(step.text()),
  8 => ChangeRemoveFactorsStep(step.text()),
  9 => ChangeNotifyStep(step.text(), notice: ChangeNotice.values[step.u8()]),
  10 => ChangeStartAppStep(step.text()),
  11 => const ChangeIssueCodesStep(),
  12 => const ChangeChangedStep(),
  13 => ChangeRefuseStep(ChangeDenial.values[step.u8()]),
  14 => const ChangeRefuseLimitedStep(),
  15 => ChangeStoredPasswordStep(step.text()),
  16 => ChangeVerifyPasswordStep(step.text()),
  17 => const ChangeVerifyNothingStep(),
  18 => const ChangeBreachedStep(),
  19 => const ChangeHashPasswordStep(),
  20 => ChangeStorePasswordStep(step.text()),
  21 => ChangeClaimStep(step.text()),
  22 => ChangeProveEmailStep(step.text()),
  23 => ChangeRevokeSessionsStep(step.text(), keep: step.optionalText()),
  24 => ChangeRevokeTokensStep(step.text(), purposes: step.texts()),
  25 => ChangeTellStep(
    step.text(),
    role: step.text(),
    event: ChangeEvent.values[step.u8()],
    method: step.text(),
    previous: step.optionalText(),
  ),
  26 => ChangeSpendLinkStep(step.text()),
  27 => ChangeSpendCodeStep(purpose: step.text(), session: step.text()),
  28 => ChangeReauthenticatedStep(step.text()),
  29 => ChangeHolderStep(contact: ChangeContact.values[step.u8()], address: step.text()),
  30 => ChangeSendLinkStep(step.text(), purpose: step.text(), address: step.text()),
  31 => ChangeSendCodeStep(
    account: step.text(),
    contact: ChangeContact.values[step.u8()],
    purpose: step.text(),
    address: step.text(),
    session: step.text(),
  ),
  32 => const ChangeAnswerLimitStep(),
  33 => const ChangeAcceptedStep(),
  34 => ChangeReplaceContactStep(step.text(), contact: ChangeContact.values[step.u8()], address: step.text()),
  35 => ChangePurgeStep(step.text()),
  36 => ChangeAppleCredentialStep(step.text()),
  37 => ChangeDeleteRowStep(step.text()),
  38 => ChangeRevokeAppleStep(step.text()),
  39 => ChangeCanSendStep(step.text()),
  40 => ChangeRoleOpenStep(step.text()),
  41 => ChangeSendProofStep(account: step.text(), address: step.text()),
  42 => ChangeProveAddressStep(step.text(), address: step.text()),
  43 => ChangeMoveRoleStep(step.text(), from: step.text(), to: step.text(), purposes: step.texts()),
  44 => ChangeWriteBanStep(step.text()),
  45 => const ChangePasskeyServedStep(),
  46 => ChangePasskeyChallengeStep(account: step.text(), session: step.text()),
  47 => const ChangeOpenPasskeyStep(),
  48 => const ChangeUnservedStep(),
  49 => ChangeSpendChallengeStep(purpose: step.text(), session: step.text()),
  50 => _checkPasskey(step),
  51 => ChangeAddPasskeyStep(step.text()),
  52 => ChangeRemovePasskeyStep(step.text()),
  final other => throw StateError('No step of a change is $other.'),
};

/// Reads a [ChangeCheckPasskeyStep]: the account of the challenge, then the
/// account.
ChangeCheckPasskeyStep _checkPasskey(KitReader step) {
  final tokenAccount = step.optionalText();
  return ChangeCheckPasskeyStep(step.text(), tokenAccount: tokenAccount);
}
