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

import 'package:fiber_backend_services/src/engine/kit.dart';
import 'package:test/test.dart';

const String traceId = '4bf92f3577b34da6a3ce929d0e0e4736';
const String parent = '00-$traceId-00f067aa0ba902b7-01';

/// A traceparent and a tracestate received, the flags the span keeps and
/// the tracestate it passes on.
final class _Continued {
  final String header;
  final String? state;
  final String flags;
  final String? kept;

  const _Continued({required this.header, required this.state, required this.flags, required this.kept});
}

void main() {
  test('continues a trace under a span of its own, as scribe did in Dart', () {
    final span = TraceSpan.continuing(parent, 'a=1,b=2')!;

    expect(span.traceId, traceId);
    expect(span.spanId, matches(RegExp(r'^[0-9a-f]{16}$')));
    expect(span.spanId, isNot('00f067aa0ba902b7'));
    expect(span.traceparent, '00-$traceId-${span.spanId}-01');
    expect(span.tracestate, 'a=1,b=2');
  });

  test('keeps the sampled flag and a tracestate as scribe did in Dart', () {
    final cases = <_Continued>[
      const _Continued(header: '00-$traceId-00f067aa0ba902b7-fe', state: null, flags: '00', kept: null),
      const _Continued(header: '00-$traceId-00f067aa0ba902b7-03', state: '', flags: '01', kept: null),
      const _Continued(header: '01-$traceId-00f067aa0ba902b7-01-more', state: 'a=é', flags: '01', kept: null),
      _Continued(
        header: 'cc-$traceId-00f067aa0ba902b7-00',
        state: 'a=${'x' * 510}',
        flags: '00',
        kept: 'a=${'x' * 510}',
      ),
      _Continued(header: '00-$traceId-00f067aa0ba902b7-01', state: 'a=${'x' * 511}', flags: '01', kept: null),
      const _Continued(header: '00-$traceId-00f067aa0ba902b7-01', state: 'a=1\tb', flags: '01', kept: null),
    ];
    for (final continued in cases) {
      final header = continued.header;
      final span = TraceSpan.continuing(header, continued.state);
      expect(span?.traceId, traceId, reason: header);
      expect(span?.traceparent, endsWith('-${continued.flags}'), reason: header);
      expect(span?.tracestate, continued.kept, reason: header);
    }
  });

  test('refuses what scribe refused in Dart', () {
    for (final header in [
      null,
      '',
      '01-$traceId-00f067aa0ba902b7-01more',
      'ff-$traceId-00f067aa0ba902b7-01',
      '0A-$traceId-00f067aa0ba902b7-01',
      '01-$traceId-00f067aa0ba902b7-01é',
      '00-${'0' * 32}-00f067aa0ba902b7-01',
      '00-$traceId-${'0' * 16}-01',
      '00-$traceId-00f067aa0ba902b7-01-extra',
    ]) {
      expect(TraceSpan.continuing(header, null), isNull, reason: header);
    }
  });

  test('starts a new unsampled trace with random identifiers', () {
    final first = TraceSpan.start();
    final second = TraceSpan.start();

    expect(
      first.traceparent,
      matches(RegExp(r'^00-[0-9a-f]{32}-[0-9a-f]{16}-00$')),
    );
    expect(first.traceparent, '00-${first.traceId}-${first.spanId}-00');
    expect(first.traceId, isNot(second.traceId));
    expect(first.tracestate, isNull);
  });
}
