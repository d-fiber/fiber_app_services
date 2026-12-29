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
import 'package:fiber_backend_services/src/engine/kit/call/codec.dart';

/// The operations of `engine_kit::op` this file calls.
abstract final class _Op {
  /// `TRACE_START`.
  static const int start = 0x0B01;

  /// `TRACE_CONTINUE`.
  static const int continuing = 0x0B02;
}

/// The span a server opens in a W3C trace, read and written by the kit so
/// that every runtime of scribe joins the same trace.
///
/// A server opens one per request: [TraceSpan.continuing] the trace of the
/// incoming `traceparent` when it trusts the caller, [TraceSpan.start] a
/// new one otherwise. It writes [traceId] on its log lines, and sends
/// [traceparent], with [tracestate] when there is one, to the services it
/// calls.
///
/// ```dart
/// final span = TraceSpan.continuing(request.headers['traceparent'], null)
///     ?? TraceSpan.start();
/// headers['traceparent'] = span.traceparent;
/// ```
final class TraceSpan {
  /// The identifier of the trace, 32 lower-case hexadecimal digits, shared
  /// by every server the request crosses.
  final String traceId;

  /// The identifier of this span, 16 lower-case hexadecimal digits, drawn
  /// at random for each span.
  final String spanId;

  /// The `traceparent` header a call to another service sends, version
  /// `00`, with this span as its parent and the sampled flag carried on.
  final String traceparent;

  /// The vendor state carried on, or null when none was kept.
  final String? tracestate;

  /// The span [spanId] of the trace [traceId], sent on as [traceparent],
  /// as the engine hands it with a request it received
  /// (`RequestHead.trace`).
  ///
  /// ```dart
  /// const span = TraceSpan(
  ///   traceId: '4bf92f3577b34da6a3ce929d0e0e4736',
  ///   spanId: '00f067aa0ba902b7',
  ///   traceparent: '00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01',
  /// );
  /// ```
  const TraceSpan({required this.traceId, required this.spanId, required this.traceparent, this.tracestate});

  /// The span [spanId] of the trace [traceId], sent on as [traceparent].
  TraceSpan._({required this.traceId, required this.spanId, required this.traceparent, required this.tracestate});

  /// The span the kit wrote to [answer].
  TraceSpan._read(KitReader answer)
    : this._(
        traceId: answer.text(),
        spanId: answer.text(),
        traceparent: answer.text(),
        tracestate: answer.optionalText(),
      );

  /// A new trace, with a new span, not sampled.
  ///
  /// ```dart
  /// TraceSpan.start().traceparent; // 00-<32 hex>-<16 hex>-00
  /// ```
  factory TraceSpan.start() => TraceSpan._read(kitCall(op: _Op.start, write: (_) {}));

  /// A new span in the trace [traceparent] names, carrying [tracestate]
  /// on, or null when [traceparent] is absent or not a header the W3C Trace
  /// Context accepts.
  ///
  /// A header of version `00` is exactly 55 characters; a later version is
  /// read for its first 55, and version `ff` is refused. The identifiers
  /// are lower-case hexadecimal and not all zeros, and only the sampled
  /// flag is kept. [tracestate] is kept when it holds 1 to 512 visible
  /// ASCII characters or spaces, and dropped otherwise.
  ///
  /// ```dart
  /// TraceSpan.continuing(
  ///   '00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01',
  ///   null,
  /// )?.traceId; // 4bf92f3577b34da6a3ce929d0e0e4736
  /// ```
  static TraceSpan? continuing(String? traceparent, String? tracestate) {
    final answer = kitCall(
      op: _Op.continuing,
      write: (arguments) => arguments
        ..optionalText(traceparent)
        ..optionalText(tracestate),
    );
    return answer.boolean() ? TraceSpan._read(answer) : null;
  }
}
