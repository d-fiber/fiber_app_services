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

part of 'query.dart';

/// What the generated transfer of the rows of a table calls on a query.
///
/// `scribe generate` writes `transferTo(owner, system)` for each table that
/// has an owner, typed with the key of the owner table, over this member;
/// a route calls `transferTo`, never this.
///
/// ```dart
/// Future<WriteResult<int>> transferTo(CustomerId owner, System system) => transferOwnership(system, owner);
/// ```
extension GeneratedFilteredQueryExtension<T extends JsonModel, W extends Where<W>, U extends Updates<U>>
    on FilteredQuery<T, W, U> {
  /// Gives the rows of this query to the account [owner], and answers how
  /// many changed hands.
  ///
  /// The rows are those the query reaches to write: the caller's own, or
  /// every row on an unscoped session. The update itself runs past the
  /// owner filter, proved by [system], since the row-level security would
  /// refuse the caller a row that is no longer its own; it is journaled as
  /// a bypass.
  Future<WriteResult<int>> transferOwnership(System system, Object owner) =>
      _transferOwner(system: system, owner: owner);
}
