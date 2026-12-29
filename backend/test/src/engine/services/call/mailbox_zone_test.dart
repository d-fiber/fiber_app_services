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
import 'dart:async';

import 'package:fiber_backend_services/src/engine/services.dart';
import 'package:test/test.dart';

const int _probeEcho = 0x1001;
const int _probeTicks = 0x1002;

void main() {
  test('runs the events of a call in its own zone, not in the zone that opened the mailbox', () async {
    // Arrange
    final firstZoneErrors = <Object>[];
    await runZonedGuarded(
      () => ServiceMailbox.call(
        _probeEcho,
        (arguments) => arguments
          ..u32(0)
          ..bytes([1]),
      ),
      (error, stack) => firstZoneErrors.add(error),
    );
    final caught = <Object>[];
    final zones = <Zone>[];
    final ownZone = Zone.current.fork(
      specification: ZoneSpecification(
        handleUncaughtError: (self, parent, zone, error, stack) => caught.add(error),
      ),
    );

    // Act
    final done = ownZone.run(
      () => ServiceMailbox.stream(
        _probeTicks,
        (arguments) => arguments
          ..u32(2)
          ..u32(1),
        (event) {
          zones.add(Zone.current);
          throw StateError('tick ${event.u32()}');
        },
      ).done,
    );
    await done;

    // Assert
    expect(zones, everyElement(same(ownZone)));
    expect(caught, hasLength(2));
    expect(firstZoneErrors, isEmpty);
  });
}
