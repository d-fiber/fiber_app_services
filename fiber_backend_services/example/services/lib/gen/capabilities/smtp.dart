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

import 'dart:convert';

import 'package:fiber_backend_services/fiber_backend_services.dart';
import 'package:services_example_services/gen/capabilities/database.dart' as gen_capabilities_database_lib;

/// The templates of this project, one static member per template of `scribe.xml`, each built once from its settings and
/// named after it, and the members of `SmtpCapability` the code of the project calls while it serves. `scribe generate`
/// writes this file from `scribe.xml`; it is never edited by hand.
abstract final class Smtp {
  /// The template `reminder`, declared in `scribe.xml`.
  static final SmtpClient<gen_capabilities_database_lib.Todo> reminder =
      SmtpClientBuilder<gen_capabilities_database_lib.Todo>('reminder')
        ..subject((data) => 'A todo is still open')
        ..text((data) => '"${data.title}" is still to do.')
        ..html((data) => '<p><strong>${htmlEscape.convert(data.title)}</strong> is still to do.</p>');

  /// Lets [address] receive emails again, after a refusal had put it on the suppression list; see
  /// `SmtpCapability.unsuppress`.
  static Future<void> unsuppress(MailAddress address) => SmtpCapability.unsuppress(address);
}
