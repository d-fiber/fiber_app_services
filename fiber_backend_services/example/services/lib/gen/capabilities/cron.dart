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
import 'package:services_example_services/src/todos/purge_done.dart' as src_todos_purge_done_lib;

/// The crons of this project, one static member per cron of `scribe.xml`, each built once from its settings and named
/// after it, and the members of `CronCapability` the code of the project calls while it serves. `scribe generate`
/// writes this file from `scribe.xml`; it is never edited by hand.
abstract final class Cron {
  /// The cron `purge-done`, declared in `scribe.xml`.
  static final CronClient purgeDone = CronClientBuilder('purge-done')
    ..schedule(Schedule.daily(times: const [TimeOfDay(hour: 3)], zone: TimeZone.europeParis))
    ..run(src_todos_purge_done_lib.purgeDone)
    ..retry(2);

  /// The state of each cron, as the fleet last wrote it; see `CronCapability.states`.
  static Future<List<CronState>> states() => CronCapability.states();

  /// Pauses [cron] across the fleet until [resume]; see `CronCapability.pause`.
  static Future<void> pause(CronClient cron) => CronCapability.pause(cron);

  /// Resumes [cron] across the fleet, from its next occurrence; see `CronCapability.resume`.
  static Future<void> resume(CronClient cron) => CronCapability.resume(cron);

  /// Runs [cron] now, on this instance, and answers whether it ran; see `CronCapability.trigger`.
  static Future<bool> trigger(CronClient cron) => CronCapability.trigger(cron);

  /// The cron named [name]: `get()` reads it, null when none has it; see `CronCapability.key`.
  static CronKey key(String name) => CronCapability.key(name);
}
