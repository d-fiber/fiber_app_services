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

import 'dart:typed_data';

import 'package:fiber_backend_services/src/engine/kit/call/call.dart';
import 'package:fiber_backend_services/src/engine/kit/call/codec.dart';
import 'package:fiber_backend_services/src/engine/services/call/mailbox.dart';
import 'package:meta/meta.dart';

/// The operations of `engine_services` this file calls.
abstract final class _Op {
  /// `HTTP_CLIENT`.
  static const int client = 0x10A0;

  /// `HTTP_DISPOSE`.
  static const int dispose = 0x10A1;

  /// `HTTP_SEND`.
  static const int send = 0x10A2;
}

/// A failure of a call over HTTP.
///
/// None quotes the body or the headers of the call, which may carry a
/// credential.
sealed class CloudHttpFailure implements Exception {
  /// What went wrong.
  final String message;

  /// A failure said by [message].
  const CloudHttpFailure(this.message);

  @override
  String toString() => 'CloudHttpFailure: $message';
}

/// An answer larger than the call allows; the same call will meet it
/// again.
final class CloudHttpRefused extends CloudHttpFailure {
  /// The status of the answer.
  final int status;

  /// The refusal of an answer of [status], said by [message].
  const CloudHttpRefused(this.status, super.message);
}

/// A provider that could not be reached, failed TLS or broke the exchange;
/// the same call may succeed later.
final class CloudHttpUnavailable extends CloudHttpFailure {
  /// The failure said by [message].
  const CloudHttpUnavailable(super.message);
}

/// A provider that did not answer within the time given to the call.
final class CloudHttpTimedOut extends CloudHttpFailure {
  /// The timeout said by [message].
  const CloudHttpTimedOut(super.message);
}

/// An answer, whatever its status: its status, its headers by lowercase
/// name, several values joined by commas, and its body, inflated when it
/// came in gzip.
///
/// ```dart
/// final answer = await client.send('GET', Uri.parse('https://example.com/'));
/// if (answer.status == 200) utf8.decode(answer.body);
/// ```
final class CloudHttpAnswer {
  /// The status of the answer.
  final int status;

  /// The headers by lowercase name, several values joined by commas.
  final Map<String, String> headers;

  /// The body, inflated when it came in gzip.
  final Uint8List body;

  /// The answer of [status] with [headers] and [body].
  const CloudHttpAnswer({required this.status, required this.headers, required this.body});
}

/// The HTTP client of the calls to the clouds, run in Rust by
/// `fiber_scribe_core/services`, each call through the mailbox of the isolate.
///
/// It holds a pool of connections per host, capped at [maxPerHost], and a
/// second pool, uncapped, for the calls that wait on purpose ([send] with
/// `poll`), so that those never take every connection from the others. A
/// call never follows a redirect, asks for and inflates gzip, reads at
/// most [maxBytes] inflated bytes and lasts at most [timeout]. The host
/// signs a call before it is sent and reads the answer.
///
/// ```dart
/// final client = await CloudHttpClient.initialize();
/// final answer = await client.send('GET', Uri.parse('https://example.com/'));
/// answer.status; // 200
/// client.dispose();
/// ```
final class CloudHttpClient {
  /// Whether [dispose] ran.
  bool _isDisposed = false;

  /// How long a call may take, from its start to the last byte of its
  /// answer.
  final Duration timeout;

  /// How many calls go to one host at once.
  final int maxPerHost;

  /// The largest answer a call reads, in bytes, inflated.
  final int maxBytes;

  /// The number of the client in Rust.
  final int _handle;

  CloudHttpClient._({
    Duration connectTimeout = const Duration(seconds: 5),
    this.timeout = const Duration(seconds: 30),
    this.maxPerHost = 32,
    this.maxBytes = 16 * 1024 * 1024,
  }) : _handle = kitCall(
         op: _Op.client,
         write: (arguments) => arguments
           ..u64(connectTimeout.inMilliseconds)
           ..u64(timeout.inMilliseconds)
           ..u32(maxPerHost)
           ..u64(maxBytes),
       ).u64() {
    kitHandles.attach(this, _handle);
  }

  /// A client whose connections open within [connectTimeout] and whose
  /// calls last at most [timeout], read at most [maxBytes] and go at most
  /// [maxPerHost] at once to one host, ready.
  static Future<CloudHttpClient> initialize({
    Duration connectTimeout = const Duration(seconds: 5),
    Duration timeout = const Duration(seconds: 30),
    int maxPerHost = 32,
    int maxBytes = 16 * 1024 * 1024,
  }) async => CloudHttpClient._(
    connectTimeout: connectTimeout,
    timeout: timeout,
    maxPerHost: maxPerHost,
    maxBytes: maxBytes,
  );

  /// Whether [dispose] ran, after which every call throws.
  bool get isDisposed => _isDisposed;

  /// The number of the client in Rust, which the signed calls to AWS and
  /// Google, sent through this client, name it by.
  @internal
  int get handle => _handle;

  /// The answer of [method] on [uri] with [headers] and [body], whatever
  /// its status; [timeout] and [maxBytes] narrow the client's for this
  /// call, and [isPolling] sends it through the pool of the calls that wait on
  /// purpose.
  ///
  /// Throws a [CloudHttpTimedOut] past its time, a [CloudHttpRefused] for
  /// an answer larger than it allows, a [CloudHttpUnavailable] when the
  /// provider cannot be reached, and a [StateError] once the client is
  /// closed.
  Future<CloudHttpAnswer> send(
    String method,
    Uri uri, {
    Map<String, String> headers = const {},
    List<int>? body,
    Duration? timeout,
    int? maxBytes,
    bool isPolling = false,
  }) async {
    final answer = await ServiceMailbox.call(_Op.send, (arguments) {
      arguments.u64(_handle);
      writeCloudCall(
        arguments: arguments,
        method: method,
        uri: uri,
        headers: headers,
        body: body,
        timeout: timeout,
        maxBytes: maxBytes,
        isPolling: isPolling,
      );
    });
    return readCloudAnswer(answer: answer);
  }

  /// Closes both pools; every call afterwards throws a [StateError]. Does
  /// nothing the second time.
  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    kitCall(op: _Op.dispose, write: (arguments) => arguments.u64(_handle));
  }
}

/// Writes the call of [method] on [uri] as the operations that send one
/// read it after their own arguments.
@internal
void writeCloudCall({
  required KitWriter arguments,
  required String method,
  required Uri uri,
  required Map<String, String> headers,
  required List<int>? body,
  required Duration? timeout,
  required int? maxBytes,
  required bool isPolling,
}) {
  arguments
    ..u8(isPolling ? 1 : 0)
    ..text(method)
    ..text('$uri')
    ..u32(headers.length);
  for (final MapEntry(:key, :value) in headers.entries) {
    arguments
      ..text(key)
      ..text(value);
  }
  arguments.u8(body == null ? 0 : 1);
  if (body != null) arguments.bytes(body);
  arguments.u8(timeout == null ? 0 : 1);
  if (timeout != null) arguments.u64(timeout.inMilliseconds);
  arguments.u8(maxBytes == null ? 0 : 1);
  if (maxBytes != null) arguments.u64(maxBytes);
}

/// The answer of a call [answer] holds, or the failure it names: codes 1
/// to 4 here, and [otherFailure] for the others, given the code.
///
/// Throws a [CloudHttpRefused], a [CloudHttpUnavailable], a
/// [CloudHttpTimedOut], what [otherFailure] gives, or a [StateError].
@internal
CloudHttpAnswer readCloudAnswer({
  required KitReader answer,
  Exception Function(int code, KitReader answer)? otherFailure,
}) {
  final code = answer.u8();
  switch (code) {
    case 0:
      final status = answer.u32();
      final headers = {
        for (var index = answer.u32(); index > 0; index--) answer.text(): answer.text(),
      };
      final body = answer.bytes();
      answer.end();
      return CloudHttpAnswer(status: status, headers: headers, body: body);
    case 1:
      throw CloudHttpRefused(answer.u32(), answer.text());
    case 2:
      throw CloudHttpUnavailable(answer.text());
    case 4:
      throw CloudHttpTimedOut(answer.text());
    case 3:
      throw StateError(answer.text());
    default:
      if (otherFailure == null) throw StateError(answer.text());
      throw otherFailure(code, answer);
  }
}
