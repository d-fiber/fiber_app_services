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

import 'dart:convert';
import 'dart:typed_data';

import 'package:fiber_backend_services/src/clients/cloud/http/cloud_exception.dart';
import 'package:fiber_backend_services/src/diagnostics/logging/trace_context.dart';
import 'package:fiber_backend_services/src/engine/services.dart'
    show
        CloudConfigurationInvalid,
        CloudConfigurationMissing,
        CloudHttpClient,
        CloudHttpRefused,
        CloudHttpTimedOut,
        CloudHttpUnavailable;
import 'package:fiber_backend_services/src/types/errors/programming_error.dart';
import 'package:meta/meta.dart';

/// The HTTP client every call to a cloud provider goes through.
///
/// The brokers, the stores and the credential sources all need the same
/// things from a call: a deadline on the whole answer, a bound on its
/// size, a bound on the connections it opens, and one family of exceptions
/// for a provider that cannot be reached. Giving them one client keeps
/// those rules in one place.
///
/// It answers any status the server sends and throws only when no usable
/// answer came: a refused connection, a timeout, a cut stream, or a body
/// larger than the call allows. What a status means belongs to the caller,
/// which knows the API it speaks; [CloudResponse.ensureSuccess] covers the
/// common reading. Redirects are not followed.
///
/// A burst of calls to one host shares at most [maxConnectionsPerHost]
/// connections, and the calls past it wait for one to free: a thousand
/// calls at once open thirty-two connections, not a thousand, each of
/// which would cost a TLS handshake to the provider and a socket to the
/// process. A call the server holds open on purpose, such as an SQS
/// receive that waits for messages, goes through [poll], on connections of
/// its own, so that it never keeps a send waiting behind it.
///
/// A caller keeps one client, sends its calls through [send], and closes it
/// when it shuts down.
///
/// ```dart
/// final client = await CloudClient.initialize();
/// final response = await client.send(
///   'GET',
///   Uri.parse('https://oauth2.googleapis.com/tokeninfo'),
/// );
/// response.ensureSuccess('the token endpoint');
/// client.dispose();
/// ```
final class CloudClient {
  /// The connections to one host [send] opens by default, 32.
  ///
  /// A thousand calls at once to a local S3 or SQS end three to six times
  /// sooner over 32 connections than over a thousand, and sooner than over
  /// 8 or 16; against a provider over TLS, each connection the cap saves
  /// is also a handshake saved.
  static const int defaultMaxConnectionsPerHost = 32;

  /// The largest answer a call reads by default, 16 MiB.
  ///
  /// It covers every answer the drivers read without a size of their own:
  /// ten queue messages of 256 KiB, even escaped twice over in JSON or
  /// encoded in base64, a page of a listing, a token. A storage download
  /// passes the largest size its file was declared with instead.
  static const int defaultMaxResponseBytes = 16 * 1024 * 1024;

  /// The longest a call waits for its whole answer, unless it passes its own.
  final Duration timeout;

  /// The most connections [send] keeps open to one host at once.
  final int maxConnectionsPerHost;

  /// The largest answer a call reads, in bytes, unless it passes its own.
  final int maxResponseBytes;

  /// The client in Rust (the services of the engine) that holds the connections
  /// of [send], capped per host, and those of [poll], uncapped: each held
  /// call needs a connection of its own, and how many there are is bounded
  /// by the readers the code declares, not by the traffic.
  final CloudHttpClient _http;

  CloudClient._({
    required this._http,
    required this.timeout,
    required this.maxConnectionsPerHost,
    required this.maxResponseBytes,
  });

  /// A client that waits [connectTimeout] for a connection and [timeout] for
  /// a whole answer, opens at most [maxConnectionsPerHost] connections to
  /// one host for [send], and reads at most [maxResponseBytes] of an answer
  /// unless a call says otherwise.
  ///
  /// Throws a [RangeError] when [maxConnectionsPerHost] or
  /// [maxResponseBytes] is under one.
  static Future<CloudClient> initialize({
    Duration connectTimeout = const Duration(seconds: 5),
    Duration timeout = const Duration(seconds: 30),
    int maxConnectionsPerHost = defaultMaxConnectionsPerHost,
    int maxResponseBytes = defaultMaxResponseBytes,
  }) async {
    RangeError.checkValueInInterval(maxConnectionsPerHost, 1, 1 << 16, 'maxConnectionsPerHost');
    RangeError.checkValueInInterval(maxResponseBytes, 1, 1 << 40, 'maxResponseBytes');
    final http = await CloudHttpClient.initialize(
      connectTimeout: connectTimeout,
      timeout: timeout,
      maxPerHost: maxConnectionsPerHost,
      maxBytes: maxResponseBytes,
    );
    return CloudClient._(
      http: http,
      timeout: timeout,
      maxConnectionsPerHost: maxConnectionsPerHost,
      maxResponseBytes: maxResponseBytes,
    );
  }

  /// The client in Rust, which the signed calls to AWS and Google send
  /// through.
  @internal
  CloudHttpClient get engine => _http;

  /// Sends [method] to [uri] with [headers] and [body].
  ///
  /// The answer is read up to [maxBytes], or [maxResponseBytes]; a larger
  /// one, counted after decompression so that a small compressed body
  /// cannot inflate past it, is cut and refused. Redirects are not
  /// followed, and the call asks for gzip.
  ///
  /// Inside a request, the call carries the `traceparent` of its
  /// [TraceContext], with its `tracestate` when there is one, so that a
  /// provider that reads the W3C Trace Context, Cloud Trace or X-Ray, joins
  /// the call to the trace of the request; a caller that sets either
  /// header itself keeps its own. AWS checks only the headers its signature
  /// names, so these two never break a signed call.
  ///
  /// Throws a [CloudTimeout] when no answer arrives within [timeout], or
  /// this call's own `timeout`; a [CloudRefusal] when the answer is larger
  /// than allowed; and a [CloudUnavailable] when the exchange fails for
  /// another reason.
  Future<CloudResponse> send(
    String method,
    Uri uri, {
    Map<String, String> headers = const {},
    List<int>? body,
    Duration? timeout,
    int? maxBytes,
  }) => _call(
    method: method,
    uri: uri,
    headers: headers,
    body: body,
    timeout: timeout,
    maxBytes: maxBytes,
    isPolling: false,
  );

  /// Sends a call that the server holds open on purpose, such as an SQS
  /// receive waiting for messages, as [send] does but on connections of
  /// its own.
  ///
  /// Sent through [send], twenty such calls waiting twenty seconds would
  /// hold twenty of the [maxConnectionsPerHost] connections, and every send
  /// behind them would wait too. The connections of [poll] are not capped.
  ///
  /// ```dart
  /// final reply = await client.poll(
  ///   'POST',
  ///   endpoint,
  ///   body: receive,
  ///   timeout: const Duration(seconds: 30),
  /// );
  /// ```
  Future<CloudResponse> poll(
    String method,
    Uri uri, {
    Map<String, String> headers = const {},
    List<int>? body,
    Duration? timeout,
    int? maxBytes,
  }) => _call(
    method: method,
    uri: uri,
    headers: headers,
    body: body,
    timeout: timeout,
    maxBytes: maxBytes,
    isPolling: true,
  );

  /// Whether [dispose] ran, after which every call throws.
  bool get isDisposed => _http.isDisposed;

  /// Closes every connection, and fails the calls still waiting.
  void dispose() => _http.dispose();

  /// Sends [method] to [uri], through the connections of [isPolling] when
  /// [isPolling] is true, as [send] describes.
  Future<CloudResponse> _call({
    required String method,
    required Uri uri,
    required Map<String, String> headers,
    required List<int>? body,
    required Duration? timeout,
    required int? maxBytes,
    required bool isPolling,
  }) async {
    final traced = {...headers, ...traceHeaders(headers)};
    final answer = await cloudCall(
      () => _http.send(
        method,
        uri,
        headers: traced,
        body: body,
        timeout: timeout,
        maxBytes: maxBytes,
        isPolling: isPolling,
      ),
    );
    return CloudResponse(status: answer.status, headers: answer.headers, bytes: answer.body);
  }
}

/// The `traceparent` of the [TraceContext] a call is sent from, with its
/// `tracestate` when there is one, unless [headers], those of the call,
/// set one already; none outside a request.
///
/// A provider that reads the W3C Trace Context, Cloud Trace or X-Ray, joins
/// the call to the trace of the request.
@internal
Map<String, String> traceHeaders(Map<String, String> headers) {
  final trace = TraceContext.current;
  if (trace == null || headers.containsKey('traceparent')) return const {};
  return {
    'traceparent': trace.traceparent,
    if (trace.tracestate case final state?) 'tracestate': state,
  };
}

/// What [call] gives, a failure of the client in Rust thrown as the
/// exception of scribe that names it: a [CloudTimeout], a [CloudRefusal]
/// with its status, a [CloudUnavailable], or a [ConfigurationError] for a
/// variable the call needs that is missing or invalid.
@internal
Future<T> cloudCall<T>(Future<T> Function() call) async {
  try {
    return await call();
  } on CloudHttpTimedOut catch (failure) {
    throw CloudTimeout(failure.message);
  } on CloudHttpRefused catch (failure) {
    throw CloudRefusal(status: failure.status, message: failure.message);
  } on CloudHttpUnavailable catch (failure) {
    throw CloudUnavailable(failure.message);
  } on CloudConfigurationMissing catch (failure) {
    throw ConfigurationError.missing(failure.variables);
  } on CloudConfigurationInvalid catch (failure) {
    throw ConfigurationError.invalid(variable: failure.variable, expected: failure.expected);
  }
}

/// An answer from a cloud provider, whatever its status.
@immutable
final class CloudResponse {
  /// The HTTP status.
  final int status;

  /// The headers, by lowercase name, several values joined by commas.
  final Map<String, String> headers;

  /// The body, as it arrived.
  final Uint8List bytes;

  /// An answer of [status], with [headers] and [bytes].
  const CloudResponse({required this.status, required this.headers, required this.bytes});

  /// Whether the status is in the 2xx range.
  bool get isSuccess => status >= 200 && status < 300;

  /// The body decoded as UTF-8 JSON, or null when it is empty.
  Object? get json => bytes.isEmpty ? null : jsonDecode(utf8.decode(bytes));

  /// Throws unless the status is a success, naming [operation].
  ///
  /// A 429 or a 5xx is a [CloudUnavailable]: the provider is overloaded or
  /// down, and the same call may succeed later. Any other failure is a
  /// [CloudRefusal], which the same call will meet again.
  void ensureSuccess(String operation) {
    if (isSuccess) return;
    final detail = _excerpt();
    if (status == 429 || status >= 500) {
      throw CloudUnavailable('$operation answered $status: $detail');
    }
    throw CloudRefusal(status: status, message: '$operation answered $status: $detail');
  }

  /// The start of the body, for an error message.
  ///
  /// Providers put an error code and a sentence there, never the request,
  /// and the excerpt stops at 300 characters so that a large page does not
  /// end up in the log.
  String _excerpt() {
    final text = utf8.decode(bytes, allowMalformed: true).trim();
    return text.length <= 300 ? text : '${text.substring(0, 300)}...';
  }
}
