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

import 'package:fiber_backend_services/src/auth/auth_client.dart';
import 'package:fiber_backend_services/src/database/realtime/table_realtime.dart';
import 'package:fiber_backend_services/src/database/table/field/field.dart';
import 'package:fiber_backend_services/src/engine/kit.dart' show SetupCapability;
import 'package:fiber_backend_services/src/service/startup/capabilities/auth_setup.dart';
import 'package:fiber_backend_services/src/service/startup/capabilities/bucket_setup.dart';
import 'package:fiber_backend_services/src/service/startup/capabilities/capability.dart';
import 'package:fiber_backend_services/src/service/startup/capabilities/cron_setup.dart';
import 'package:fiber_backend_services/src/service/startup/capabilities/database_setup.dart';
import 'package:fiber_backend_services/src/service/startup/capabilities/mail_setup.dart';
import 'package:fiber_backend_services/src/service/startup/capabilities/queue_setup.dart';
import 'package:fiber_backend_services/src/service/startup/capabilities/sms_setup.dart';
import 'package:fiber_backend_services/src/service/startup/capabilities/valkey_setup.dart';
import 'package:fiber_backend_services/src/types/models/json_model.dart';
import 'package:meta/meta.dart';

/// Every capability of a server, one for each [SetupCapability] and at
/// its index: Valkey, the database with the [realtimes] of the project,
/// the mail, the SMS, the storage, `auth` for the [roles] of the project,
/// the queues and the crons.
///
/// The engine decides which of them are initialized, in what order, and
/// the order their work starts and they are disposed of; the server
/// reaches each one here by
/// the capability the engine names.
///
/// ```dart
/// final capabilities = serverCapabilities(roles: server.roles);
/// await capabilities[SetupCapability.mail.index].initialize(setup);
/// ```
@internal
List<Capability> serverCapabilities({
  List<AuthClient> roles = const [],
  List<TableRealtime<JsonModel, Where<Object?>>> realtimes = const [],
}) => List.unmodifiable(
  SetupCapability.values
      .map(
        (capability) => switch (capability) {
          SetupCapability.valkey => const ValkeySetup(),
          SetupCapability.database => DatabaseSetup(realtimes: realtimes),
          SetupCapability.mail => const MailSetup(),
          SetupCapability.sms => const SmsSetup(),
          SetupCapability.bucket => const BucketSetup(),
          SetupCapability.auth => AuthSetup(roles: roles),
          SetupCapability.queue => const QueueSetup(),
          SetupCapability.cron => const CronSetup(),
        },
      )
      .toList(),
);
