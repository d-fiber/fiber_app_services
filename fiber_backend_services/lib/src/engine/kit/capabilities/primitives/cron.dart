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

/// The operations of `engine_kit::op` this file calls.
abstract final class _Op {
  /// `CRON_KEY`.
  static const int key = 0x1701;
}

/// The keys the cron [cron] writes in the cache store, named by the kit the
/// same for every language; the store puts its own prefix before each.
///
/// These five keys are everything a cron writes: the two locks that keep a
/// fleet in step and the three of its state. A project that changes
/// language keeps its Valkey, and finds its crons where it left them.
///
/// ```dart
/// const keys = CronKeyNames('digest');
/// keys.running; // cron:running:digest
/// keys.occurrence(DateTime.utc(2026, 10, 22)); // cron:lock:digest:1792627200000
/// ```
extension type const CronKeyNames(String cron) {
  /// The lock of the occurrence due [at], which one instance takes to run
  /// it.
  String occurrence(DateTime at) => _key(kind: 0, atMs: at.millisecondsSinceEpoch);

  /// The lease of the try under way.
  String get running => _key(kind: 1);

  /// The last try.
  String get lastTry => _key(kind: 2);

  /// When the cron last succeeded.
  String get lastSuccess => _key(kind: 3);

  /// Whether the cron is paused.
  String get paused => _key(kind: 4);

  /// The key of [kind], of the occurrence at [atMs] for the lock.
  String _key({required int kind, int atMs = 0}) => kitCall(
    op: _Op.key,
    write: (arguments) => arguments
      ..text(cron)
      ..u8(kind)
      ..i64(atMs),
  ).text();
}
