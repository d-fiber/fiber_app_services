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

import 'package:fiber_backend_services/src/auth/tables/gen/database.dart';
import 'package:fiber_backend_services/src/database/table/query/query.dart';
import 'package:fiber_backend_services/src/database/table/write/write_result.dart';
import 'package:fiber_backend_services/src/engine/kit.dart' as kit;
import 'package:fiber_backend_services/src/environment/policy.dart';
import 'package:fiber_backend_services/src/types/values/clock.dart';
import 'package:fiber_backend_services/src/types/values/identifier.dart';

/// The passkeys of the accounts, as `__passkeys__` keeps them.
///
/// `AuthCapability.initialize` builds one for the server. A passkey is found by
/// the identifier its authenticator chose, unique among all accounts; its
/// counter only grows, so an authenticator cloned and used behind the
/// original is refused at its first use after the other.
///
/// ```dart
/// final passkey = await store.add(accountId, checked, name: 'Phone');
/// await store.used(id: passkey!.id, signCount: 12, isCounted: true); // true
/// ```
final class PasskeyStore {
  /// The most passkeys one account keeps, `passkeys.per_account` of the
  /// policy.
  static int get perAccount => Policy.count('passkeys.per_account');

  /// Keeps the passkey [checked] for [accountId], named [name], and
  /// answers it, or null when its credential is already registered or the
  /// account holds [perAccount] passkeys.
  Future<Passkey?> add({required AccountId accountId, required kit.NewPasskey checked, String? name}) async {
    if ((await account(accountId).get()).length >= perAccount) return null;
    final written = await passkeyTable.insert(
      PasskeyDraft(
        id: PasskeyId(Identifier.next()),
        accountId: accountId,
        credentialId: checked.credentialId,
        publicKey: checked.publicKey,
        algorithm: checked.algorithm,
        signCount: checked.signCount,
        name: name,
        backedUp: checked.isBackedUp,
      ),
    );
    return switch (written) {
      Written(:final value) => value,
      Rejected() => null,
    };
  }

  /// The passkey of the credential [credentialId], which `get()` reads,
  /// null when there is none.
  UniqueQuery<Passkey, PasskeyWhere, PasskeyUpdate, PasskeyDraft> credentialId(String credentialId) =>
      passkeyTable.credentialId(credentialId);

  /// Records a use of the passkey [id] that signed [signCount], and
  /// answers whether the count is believable.
  ///
  /// When [isCounted], the count kept must be below [signCount]: one that
  /// is not means a copy of the passkey signed in between. Most synced
  /// passkeys sign zero every time, and are not counted. The new count is
  /// written in the same statement that compares it, so two uses at once
  /// cannot both pass with one count.
  Future<bool> used({required PasskeyId id, required int signCount, required bool isCounted}) async {
    final written = await passkeyTable
        .where((o) {
          o.id.eq(id);
          if (isCounted) o.signCount.lt(signCount);
          return o;
        })
        .update((o) => o.signCount(signCount)..lastUsedAt(Clock.now()));
    return switch (written) {
      Written(value: 1) => true,
      _ => false,
    };
  }

  /// The passkeys of [accountId], which [AccountPasskeys.get] reads.
  AccountPasskeys account(AccountId accountId) => AccountPasskeys._(accountId);
}

/// The passkeys of one account, as [PasskeyStore.account] selects them.
final class AccountPasskeys {
  /// The account the passkeys belong to.
  final AccountId _accountId;

  /// The passkeys of [_accountId].
  const AccountPasskeys._(this._accountId);

  /// The passkeys, the most recently made first, `PasskeyStore.perAccount`
  /// at most.
  Future<List<Passkey>> get() => passkeyTable
      .where((o) => o.accountId.eq(_accountId))
      .order((o) => o.createdAt, isDescending: true)
      .limit(PasskeyStore.perAccount)
      .get();

  /// The passkey [id] of this account, which [AccountPasskey.delete]
  /// removes; a passkey of another account is never reached.
  AccountPasskey key(PasskeyId id) => AccountPasskey._(accountId: _accountId, id: id);
}

/// One passkey of one account, as [AccountPasskeys.key] selects it.
final class AccountPasskey {
  /// The account the passkey must belong to.
  final AccountId _accountId;

  /// The passkey.
  final PasskeyId _id;

  /// The passkey [_id] of [_accountId].
  const AccountPasskey._({required this._accountId, required this._id});

  /// Removes the passkey when it belongs to the account, and answers
  /// whether it existed there.
  Future<bool> delete() async =>
      switch (await passkeyTable.where((o) => o.id.eq(_id)..accountId.eq(_accountId)).delete()) {
        Written(:final value) => value > 0,
        Rejected() => false,
      };
}
