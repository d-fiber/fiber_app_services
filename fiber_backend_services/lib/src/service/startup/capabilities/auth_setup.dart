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
import 'package:fiber_backend_services/src/auth/auth_settings.dart';
import 'package:fiber_backend_services/src/service/startup/capabilities/capability.dart';
import 'package:fiber_observable/fiber_observable.dart';
import 'package:meta/meta.dart';

/// `auth`, which is initialized when the project declares a role and brings its
/// sweep, a cron.
///
/// It is initialized after the mail, so that `AuthSettings.from` sees `MAIL_URL`
/// and asks for `PUBLIC_URL`, and before the `initialize()` of the services of the project, which
/// may give the callbacks of `AuthCapability`. Without a role, none of its
/// variables is read.
@internal
final class AuthSetup implements Capability {
  /// The roles of the accounts of the project, none when it declares none.
  final List<AuthClient> roles;

  /// The setup of `auth` for the [roles] of the project.
  const AuthSetup({this.roles = const []});

  @override
  String get name => 'auth';

  @override
  Observable<bool> get isInitialized => AuthCapability.isInitialized;

  @override
  Future<void> initialize(CapabilitySetup setup) async {
    await AuthCapability.initialize(
      AuthSettings.from(setup.environment),
      roles: roles,
    );
    setup.addCron(AuthCapability.sweep);
  }

  @override
  void start() {}

  @override
  Future<void> dispose() => AuthCapability.dispose();
}
