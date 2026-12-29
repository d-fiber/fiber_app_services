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

void main() {
  test('writes and reads the field of a presence', () {
    final field = presenceField(key: 'ana', state: '{"name":"Ana"}', until: 1761000000000);
    expect(
      field,
      '{"key":"ana","state":{"name":"Ana"},"until":1761000000000}',
    );
    final read = readPresenceField(field)!;
    expect(read.key, 'ana');
    expect(read.state, '{"name":"Ana"}');
    expect(read.until, 1761000000000);
    expect(readPresenceField('{"key":"ana","until":5}'), isNull);
  });

  test('writes and reads the changes of a presence', () {
    final joined = readPresenceChange(presenceJoin(ref: 'r1', key: 'ana', state: '[1]'))!;
    final left = readPresenceChange(presenceLeave(ref: 'r1', key: 'ana'))!;

    expect(joined.ref, 'r1');
    expect(joined.key, 'ana');
    expect(joined.state, '[1]');
    expect(left.ref, 'r1');
    expect(left.key, 'ana');
    expect(left.state, isNull);
    expect(readPresenceChange('{"join":{"ref":1}}'), isNull);
  });
}
