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

import 'package:fiber_backend_services/src/queue/queue_capability.dart';
import 'package:fiber_backend_services/src/service/startup/capabilities/capability.dart';
import 'package:fiber_observable/fiber_observable.dart';
import 'package:meta/meta.dart';

/// The queues, which are initialized on the broker of `QUEUE_URL` when there is one
/// to consume: a queue of the project, or the queue of the mail or of the
/// SMS.
///
/// `QUEUE_URL` is required then, and never read otherwise, since nothing
/// would be consumed. Their consumers start once the database has
/// migrated.
@internal
final class QueueSetup implements Capability {
  /// The setup of the queues, which holds nothing.
  const QueueSetup();

  @override
  String get name => 'queue';

  @override
  Observable<bool> get isInitialized => QueueCapability.isInitialized;

  @override
  Future<void> initialize(CapabilitySetup setup) => QueueCapability.initialize(
    setup.environment.get<String>('QUEUE_URL'),
    queues: setup.queues,
  );

  @override
  void start() => QueueCapability.start();

  @override
  Future<void> dispose() => QueueCapability.dispose();
}
