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

import 'package:fiber_app_services/src/device/follow/daemon_listens.dart';
import 'package:fiber_app_services/src/events/hub/event_hub.dart';
import 'package:fiber_core_services/generated.dart';

/// What the services of an app add around their start and their disposal:
/// the events are held while the services start, and what a service
/// follows on the device from its `initialize()` ends with the services.
///
/// The generated `Services` gives it to its scope, as
/// `ServiceScope(hooks: AppScopeHooks())`.
final class AppScopeHooks extends ScopeHooks {
  /// What the services follow on the device from their `initialize()`.
  final DaemonListens _daemonListens = DaemonListens();

  /// Hooks with nothing followed yet.
  AppScopeHooks();

  /// Runs [create] with the events held, so that an event sent from an
  /// `initialize()` reaches the services that listen from theirs, and keeps
  /// what it follows on the device to be ended by [dispose].
  @override
  Future<void> create(CreateServices create) async {
    EventHub.instance.hold();
    await _daemonListens.run(create);
    EventHub.instance.release();
  }

  /// Ends what the services follow on the device and closes the listens of
  /// the events, so that a disposed service hears nothing more.
  @override
  Future<void> dispose() async {
    _daemonListens.cancel();
    await EventHub.instance.reset();
  }
}
