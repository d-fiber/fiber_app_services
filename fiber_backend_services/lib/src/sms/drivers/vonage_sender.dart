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

import 'package:fiber_backend_services/src/clients/cloud/http/cloud_client.dart';
import 'package:fiber_backend_services/src/engine/services.dart' show SmsDriverHandle;
import 'package:fiber_backend_services/src/sms/message/sms_message.dart';
import 'package:fiber_backend_services/src/sms/transport/sms_sender.dart';
import 'package:fiber_backend_services/src/types/values/clock.dart';

/// The SMS of Vonage, sent through its SMS API.
///
/// One call per message: `POST /sms/json`, a form with `from`, `to` and
/// `text`, and `type=unicode` when the text holds a character beyond ASCII,
/// the credentials in an HTTP Basic header rather than in the body. Vonage
/// answers 200 whatever happened and gives a status per message: `0` is
/// taken, `1` (throttled) and `5` (internal error) are tried again, and any
/// other status, a number barred or credentials refused, is a refusal for
/// good.
///
/// ```dart
/// final sender = await VonageSender.initialize(key: 'abcd1234', secret: 'the secret', from: 'Scribe');
/// ```
final class VonageSender implements SmsSender {
  /// The number or the name the messages come from.
  final String from;

  /// The client each call goes through.
  final CloudClient _client;

  /// The driver in Rust that writes, sends and reads each call.
  final SmsDriverHandle _driver;

  VonageSender._({required this._client, required this._driver, required this.from});

  /// A sender signing in with [key] and [secret], sending from [from], a
  /// number or a name, at [base].
  static Future<VonageSender> initialize({
    required String key,
    required String secret,
    required String from,
    Uri? base,
    CloudClient? client,
  }) async {
    final cloud = client ?? await CloudClient.initialize(timeout: providerTimeout);
    final driver = await SmsDriverHandle.initializeVonage(
      client: cloud.engine,
      base: base ?? Uri.https('rest.nexmo.com'),
      key: key,
      secret: secret,
      from: from,
    );
    return VonageSender._(client: cloud, driver: driver, from: from);
  }

  @override
  Future<void> send(SmsMessage message) => cloudCall(
    () => _driver.send(
      to: message.to,
      text: message.text,
      now: Clock.now(),
      trace: traceHeaders(const {}),
    ),
  );

  @override
  void dispose() {
    _driver.dispose();
    _client.dispose();
  }
}
