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

import 'package:fiber_backend_services/src/auth/auth_capability.dart';
import 'package:fiber_backend_services/src/auth/auth_client.dart';
import 'package:fiber_backend_services/src/auth/contact/contact.dart';
import 'package:fiber_backend_services/src/auth/device/device_proof.dart';
import 'package:fiber_backend_services/src/auth/sign_in/pending_sign_up.dart';
import 'package:fiber_backend_services/src/auth/sign_in/sign_in_result.dart';
import 'package:fiber_backend_services/src/auth/sign_in/sign_in_steps.dart';
import 'package:fiber_backend_services/src/engine/kit.dart' as kit;

/// Sends the code that signs [raw], an address of [contact], in to
/// [role] from [device], or creates the account with [fields] when no
/// account of the role holds the address, and answers the challenge to
/// confirm.
///
/// It answers [ChallengeRequired] whether an account holds the address or
/// not, so a caller learns nothing of who has an account. A malformed
/// address, a phone outside the prefixes of the role, or fields that JSON
/// cannot keep answer [SignInRefusal.invalidInput]; a limiter that refuses
/// answers [SignInRefusal.tooManyAttempts]. A code by email while no
/// email can leave answers [SignInRefusal.mailUnavailable], and a code by
/// SMS while no SMS can leave [SignInRefusal.smsUnavailable], before
/// anything is counted.
///
/// ```dart
/// await sendCode(role, Contact.phone, '+33612345678', device, const {});
/// ```
Future<SignInResult> sendCode({
  required AuthClient role,
  required Contact contact,
  required String raw,
  required DeviceProof device,
  required Map<String, Object?> fields,
}) async {
  final payload = pendingSignUp(hash: null, fields: fields);
  final entry = kit.SignInEntry.sendCode(
    contact: contact == Contact.phone ? kit.SignInContact.phone : kit.SignInContact.email,
    address: contact.normalize(role: role, raw: raw),
    isFieldsKept: payload != null,
    isSmsSendable: AuthCapability.runtime.messages.isSmsAllowed,
  );
  return (await runSignIn(role: role, entry: entry, device: device, payload: payload))!;
}

/// Confirms the [challenge] of [role] with [code], from the [device] it was
/// sent for, and answers how the sign-in ended.
///
/// A code of a new device opens its session; a code of a sign-in by email
/// or by SMS proves its address and opens a session on a trusted device; a
/// code of a sign-up creates its account. The limiter of the caller counts
/// each confirmation as a sign-in. A code takes five wrong guesses before
/// it is removed, and a code sent for another device stays in place for its
/// owner. A code sent to an address the account no longer holds opens
/// nothing, and a sign-up whose address an account took in the meantime
/// answers [SignInRefusal.unavailable].
///
/// An address proven here for the first time hands the account to the
/// person who proved it, and removes what it gained before, its password
/// included: its owner sets a new one through `passwords.set` if they
/// want one. The sessions close once more after the proof is written, so
/// that a sign-in of whoever made the account, under way meanwhile, keeps
/// none. A sign-up asks the admission of the role again, since the account
/// it answered for did not exist yet.
Future<SignInResult> confirmCode({
  required AuthClient role,
  required String challenge,
  required String code,
  required DeviceProof device,
}) async => (await runSignIn(
  role: role,
  entry: const kit.SignInEntry.confirm(),
  device: device,
  challenge: challenge,
  secret: code,
))!;
