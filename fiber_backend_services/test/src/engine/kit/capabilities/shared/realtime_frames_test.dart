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
  test('writes the frames a socket sends its client', () {
    expect(startFrame(), '{"type":"open"}');
    expect(
      eventFrame(topic: 'todo:7', data: '{"a":1}', id: '5-0'),
      '{"type":"event","topic":"todo:7","id":"5-0","data":{"a":1}}',
    );
    expect(replyFrame('null'), '{"type":"reply","data":null}');
    expect(gapFrame('todos'), '{"type":"gap","family":"todos"}');
    expect(
      errorFrame(kind: 'invalid', message: 'Bad.', field: 'title'),
      '{"type":"error","error":{"kind":"invalid","message":"Bad.","field":"title"}}',
    );
    expect(
      presenceStateFrame(
        topic: 'room:1',
        members: const [FramedPresence(ref: 'r1', key: 'ana', state: '1')],
      ),
      '{"type":"presence","topic":"room:1","state":{"ana":[{"ref":"r1","state":1}]}}',
    );
    expect(
      presenceJoinFrame(
        topic: 'room:1',
        member: const FramedPresence(ref: 'r1', key: 'ana', state: '1'),
      ),
      '{"type":"presence","topic":"room:1","joins":{"ana":[{"ref":"r1","state":1}]},"leaves":{}}',
    );
    expect(
      presenceLeaveFrame(topic: 'room:1', ref: 'r1', key: 'ana'),
      '{"type":"presence","topic":"room:1","joins":{},"leaves":{"ana":[{"ref":"r1"}]}}',
    );
  });

  test('reads a track frame, the since of an opening and a place', () {
    expect(readTrackFrame('{"type":"track","state":[1]}'), '[1]');
    expect(readTrackFrame('{"type":"track","state":1,"x":2}'), isNull);
    expect(readSince(text: 'todos:5-0,bad,chat:6-1', limit: 100), {
      'todos': '5-0',
      'chat': '6-1',
    });
    expect(isRealtimePlace('5-0'), isTrue);
    expect(isRealtimePlace('5'), isFalse);
    expect(compareRealtimePlaces('5-1', '5-0'), 1);
    expect(compareRealtimePlaces('4-9', '5-0'), -1);
    expect(() => compareRealtimePlaces('x', '5-0'), throwsFormatException);
  });
}
