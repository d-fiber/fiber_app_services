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
import 'package:services_example_services/models/reminder.dart' as models_reminder_lib;
import 'package:services_example_services/src/reminders/deliver_reminder.dart' as src_reminders_deliver_reminder_lib;

/// The queues of this project, one static member per queue of `scribe.xml`, each built once from its settings and named
/// after it, and the members of `QueueCapability` the code of the project calls while it serves. `scribe generate`
/// writes this file from `scribe.xml`; it is never edited by hand.
abstract final class Queue {
  /// The queue `reminders`, declared in `scribe.xml`.
  static final QueueClient<models_reminder_lib.Reminder> reminders =
      QueueClientBuilder<models_reminder_lib.Reminder>('reminders')
        ..handle(src_reminders_deliver_reminder_lib.deliverReminder)
        ..retries(3);

  /// How many messages wait in each queue, `null` where the broker cannot tell; see `QueueCapability.status`.
  static Future<Map<String, int?>> status() => QueueCapability.status();
}
