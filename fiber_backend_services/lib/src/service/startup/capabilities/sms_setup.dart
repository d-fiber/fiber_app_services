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

import 'package:fiber_backend_services/src/engine/kit.dart' as kit;
import 'package:fiber_backend_services/src/service/startup/capabilities/capability.dart';
import 'package:fiber_backend_services/src/sms/sms_capability.dart';
import 'package:fiber_observable/fiber_observable.dart';
import 'package:meta/meta.dart';

/// The SMS, which are initialized when `SMS_URL` is set and bring their queue.
///
/// On a staging server they go only to the numbers that start with a
/// prefix of `SMS_ALLOW`. A project without `SMS_URL` sends no SMS, and
/// `auth` sends none of its codes that way.
@internal
final class SmsSetup implements Capability {
  /// The setup of the SMS, which holds nothing.
  const SmsSetup();

  @override
  String get name => 'sms';

  @override
  Observable<bool> get isInitialized => SmsCapability.isInitialized;

  @override
  Future<void> initialize(CapabilitySetup setup) async {
    final environment = setup.environment;
    final url = environment.get<String>('SMS_URL');
    final allow = kit.readSmsAllow(environment.get<List<String>>('SMS_ALLOW', fallback: const []), isTrimmed: true);
    if (!allow.isValid) throw SmsCapability.invalidAllow();
    await SmsCapability.initialize(url, allow: allow.prefixes);
    setup.addQueue(SmsCapability.queue);
  }

  @override
  void start() {}

  @override
  Future<void> dispose() async => SmsCapability.dispose();
}
