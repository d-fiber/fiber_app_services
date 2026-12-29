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
import 'package:fiber_backend_services/src/engine/services/call/mailbox.dart';
import 'package:fiber_backend_services/src/engine/services/clients/cloud/signed_calls.dart';
import 'package:fiber_backend_services/src/engine/services/clients/http/cloud_http_client.dart';

/// The operations of `engine_services` this file calls.
abstract final class _Op {
  /// `SMS_TWILIO`.
  static const int twilio = 0x2000;

  /// `SMS_VONAGE`.
  static const int vonage = 0x2001;

  /// `SMS_BREVO`.
  static const int brevo = 0x2002;

  /// `SMS_OVH`.
  static const int ovh = 0x2003;

  /// `SMS_SNS`.
  static const int sns = 0x2004;

  /// `SMS_DISPOSE`.
  static const int dispose = 0x2005;

  /// `SMS_SEND`.
  static const int send = 0x2006;
}

/// The driver of a provider of text messages, run in Rust by
/// `fiber_scribe_core/services`: Twilio, Vonage, Brevo, OVHcloud or Amazon SNS,
/// written once for every language.
///
/// A send fails as the signed calls do: a 429, a 5xx or a provider that
/// says it is busy as a [CloudHttpUnavailable], which a later send may
/// pass, any other failure as a [CloudHttpRefused].
///
/// ```dart
/// final driver = await SmsDriverHandle.initializeBrevo(client: client, base: Uri.https('api.brevo.com'), key: key, sender: 'Fiber');
/// await driver.send(to: '+33612345678', text: 'Your code is 4242', now: DateTime.now());
/// ```
final class SmsDriverHandle {
  /// The number of the driver in Rust.
  final int _handle;

  /// Whether [dispose] ran.
  bool _isDisposed = false;

  SmsDriverHandle._(this._handle) {
    kitHandles.attach(this, _handle);
  }

  /// Twilio for [account], signed in as [user] with [secret], from the
  /// number [from] or the [messagingService]: exactly one of them, or an
  /// [ArgumentError].
  static Future<SmsDriverHandle> initializeTwilio({
    required CloudHttpClient client,
    required Uri base,
    required String account,
    required String user,
    required String secret,
    String? from,
    String? messagingService,
  }) async {
    final answer = kitCall(
      op: _Op.twilio,
      write: (arguments) => arguments
        ..u64(client.handle)
        ..text('$base')
        ..text(account)
        ..text(user)
        ..text(secret)
        ..optionalText(from)
        ..optionalText(messagingService),
    );
    if (answer.u8() != 0) {
      throw ArgumentError('Give exactly one of from and messagingService.');
    }
    return SmsDriverHandle._(answer.u64());
  }

  /// Vonage under [key] and [secret], from the name or number [from].
  static Future<SmsDriverHandle> initializeVonage({
    required CloudHttpClient client,
    required Uri base,
    required String key,
    required String secret,
    required String from,
  }) async => SmsDriverHandle._(
    kitCall(
      op: _Op.vonage,
      write: (arguments) => arguments
        ..u64(client.handle)
        ..text('$base')
        ..text(key)
        ..text(secret)
        ..text(from),
    ).u64(),
  );

  /// Brevo under the API [key], from the name [sender].
  static Future<SmsDriverHandle> initializeBrevo({
    required CloudHttpClient client,
    required Uri base,
    required String key,
    required String sender,
  }) async => SmsDriverHandle._(
    kitCall(
      op: _Op.brevo,
      write: (arguments) => arguments
        ..u64(client.handle)
        ..text('$base')
        ..text(key)
        ..text(sender),
    ).u64(),
  );

  /// OVHcloud for the SMS [service] and its [sender], signed with the keys
  /// of the application and of the consumer on the time of OVHcloud, read
  /// once.
  static Future<SmsDriverHandle> initializeOvh({
    required CloudHttpClient client,
    required Uri base,
    required String applicationKey,
    required String applicationSecret,
    required String consumerKey,
    required String service,
    required String sender,
  }) async => SmsDriverHandle._(
    kitCall(
      op: _Op.ovh,
      write: (arguments) => arguments
        ..u64(client.handle)
        ..text('$base')
        ..text(applicationKey)
        ..text(applicationSecret)
        ..text(consumerKey)
        ..text(service)
        ..text(sender),
    ).u64(),
  );

  /// Amazon SNS at [base], its calls signed by [api], from the [senderId]
  /// and the [origination] number when given, each send within [timeout].
  static Future<SmsDriverHandle> initializeSns({
    required AwsSignedApi api,
    required Uri base,
    required Duration timeout,
    String? senderId,
    String? origination,
  }) async => SmsDriverHandle._(
    kitCall(
      op: _Op.sns,
      write: (arguments) => arguments
        ..u64(api.handle)
        ..text('$base')
        ..optionalText(senderId)
        ..optionalText(origination)
        ..i64(timeout.inMilliseconds),
    ).u64(),
  );

  /// Sends [text] to [to], a number in E.164, at [now], with the headers
  /// of the [trace] the call joins, `traceparent` and `tracestate`, which
  /// a driver of SNS leaves out of its signature.
  Future<void> send({
    required String to,
    required String text,
    required DateTime now,
    Map<String, String> trace = const {},
  }) async {
    final answer = await ServiceMailbox.call(
      _Op.send,
      (arguments) => arguments
        ..u64(_handle)
        ..i64(now.millisecondsSinceEpoch)
        ..text(to)
        ..text(text)
        ..texts([
          for (final MapEntry(:key, :value) in trace.entries) ...[key, value],
        ]),
    );
    switch (answer.u8()) {
      case 0:
        answer.end();
      case 1:
        throw CloudHttpRefused(answer.u32(), answer.text());
      case 2:
        throw CloudHttpUnavailable(answer.text());
      case 4:
        throw CloudHttpTimedOut(answer.text());
      case 5:
        throw CloudConfigurationMissing(answer.text());
      case 6:
        throw CloudConfigurationInvalid(variable: answer.text(), expected: answer.text());
      default:
        throw StateError(answer.text());
    }
  }

  /// Whether [dispose] ran, after which every send throws.
  bool get isDisposed => _isDisposed;

  /// Closes the HTTP client the driver sends through; a driver of SNS
  /// leaves its API to its owner. Does nothing the second time.
  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    kitCall(op: _Op.dispose, write: (arguments) => arguments.u64(_handle));
  }
}
