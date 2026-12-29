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

// GENERATED CODE - DO NOT MODIFY BY HAND

import 'package:fiber_backend_services/fiber_backend_services.dart';

/// The roles of this project, one static member per role of `scribe.xml`, each built once from its settings and named
/// after it, and the members of `AuthCapability` the code of the project calls while it serves. `scribe generate`
/// writes this file from `scribe.xml`; it is never edited by hand.
abstract final class Auth {
  /// The role `user`, declared in `scribe.xml`.
  static final AuthClient user = AuthClientBuilder('user')..phonePrefix('+33');

  /// New tokens for the refresh token [refreshToken], or null when it opens nothing; see `AuthCapability.refresh`.
  static Future<SessionTokens?> refresh(String refreshToken) => AuthCapability.refresh(refreshToken);

  /// Closes the session [sessionId]; see `AuthCapability.signOut`.
  static Future<void> signOut(SessionId sessionId) => AuthCapability.signOut(sessionId);

  /// Closes every session of [accountId]; see `AuthCapability.signOutEverywhere`.
  static Future<void> signOutEverywhere(AccountId accountId) => AuthCapability.signOutEverywhere(accountId);

  /// Bans [accountId] for [reason], until [until] or for good, and closes its sessions; see `AuthCapability.ban`.
  static Future<void> ban(AccountId accountId, {required String reason, DateTime? until}) =>
      AuthCapability.ban(accountId, reason: reason, until: until);

  /// Lifts the ban of [accountId]; see `AuthCapability.unban`.
  static Future<void> unban(AccountId accountId) => AuthCapability.unban(accountId);

  /// Moves [accountId] to [role], closes every session of the account and answers what became of it; see
  /// `AuthCapability.changeRole`.
  static Future<AccountChange> changeRole(AccountId accountId, AuthClient role) =>
      AuthCapability.changeRole(accountId, role);

  /// Runs [callback] each time [changeRole] moves an account to another role; see `AuthCapability.onRoleChanged`.
  static void onRoleChanged(Future<void> Function(AccountEvent event) callback) =>
      AuthCapability.onRoleChanged(callback);

  /// Deletes [accountId] and everything that hangs on it, without a proof, and answers whether it existed; see
  /// `AuthCapability.deleteAccount`.
  static Future<bool> deleteAccount(AccountId accountId) => AuthCapability.deleteAccount(accountId);

  /// Sends [accountId] a link that proves its email, and answers whether one was sent; see
  /// `AuthCapability.requestEmailVerification`.
  static Future<bool> requestEmailVerification(AccountId accountId) =>
      AuthCapability.requestEmailVerification(accountId);

  /// Spends the email link [link], and answers whether it proved an email; see `AuthCapability.verifyEmail`.
  static Future<bool> verifyEmail(String link) => AuthCapability.verifyEmail(link);
}
