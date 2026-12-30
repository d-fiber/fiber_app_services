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

import 'package:fiber_app_services/src/device/daemon.dart';
import 'package:fiber_app_services/src/device/model/daemon_topic.dart';
import 'package:fiber_app_services/src/device/model/power/device_battery.dart';
import 'package:fiber_app_services/src/events/definition/event_name.dart';
import 'package:fiber_app_services/src/events/event_stream.dart';
import 'package:fiber_app_services/src/service/scope/app_scope_hooks.dart';
import 'package:fiber_app_services/src/service/service_tools.dart';
import 'package:fiber_core_services/fiber_core_services.dart';
import 'package:fiber_core_services/generated.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/daemon/fake_device_source.dart';

final class _BatteryFollower extends ServiceImpl {
  final List<DeviceBattery> heard = [];

  _BatteryFollower();

  @override
  Future<void> initialize() async => daemon.battery.stream.listen(heard.add);
}

void main() {
  late ServiceScope scope;
  setUp(() => scope = ServiceScope(hooks: AppScopeHooks()));

  test('an event sent while the services start reaches a service that listens later', () async {
    // Arrange
    const paid = EventStream<String>.internal(EventName('paid'));
    final heard = <String>[];

    // Act
    await scope.initialize(() async {
      paid.sendInternal('o1');
      paid.listen(heard.add);
    });

    // Assert
    expect(heard, ['o1']);
  });

  test('dispose closes the listens of the events', () async {
    // Arrange
    const paid = EventStream<String>.internal(EventName('paid'));
    final heard = <String>[];
    await scope.initialize(() async => paid.listen(heard.add));

    // Act
    await scope.dispose();
    paid.sendInternal('o1');

    // Assert
    expect(heard, isEmpty);
  });

  test('a failed start closes the listens of the events', () async {
    // Arrange
    const paid = EventStream<String>.internal(EventName('paid'));
    final heard = <String>[];

    // Act
    final start = scope.initialize(() async {
      paid.listen(heard.add);
      throw StateError('no network');
    });
    await expectLater(start, throwsStateError);
    paid.sendInternal('o1');

    // Assert
    expect(heard, isEmpty);
  });

  group('what the services follow on the device', () {
    setUp(() {
      TestWidgetsFlutterBinding.ensureInitialized();
      Daemon.instance.debugReset();
    });
    tearDown(Daemon.instance.debugReset);

    test('dispose ends a stream of a part listened to from initialize', () async {
      // Arrange
      final heard = <DeviceBattery>[];
      await scope.initialize(() async => Daemon.instance.battery.stream.listen(heard.add));

      // Act
      await scope.dispose();
      Daemon.instance.debugOverride(fakeDevice(10));
      await pumpEventQueue();

      // Assert
      expect(heard, isEmpty);
    });

    test('dispose ends what the initialize of a service listens to on its daemon', () async {
      // Arrange
      final follower = _BatteryFollower();
      final slot = scope.slot<_BatteryFollower>();
      await scope.initialize(() => slot.start(service: follower, implementation: follower));

      // Act
      await scope.dispose();
      Daemon.instance.debugOverride(fakeDevice(10));
      await pumpEventQueue();

      // Assert
      expect(follower.heard, isEmpty);
    });

    test('dispose ends a follow made from what initialize started', () async {
      // Arrange
      var changes = 0;
      await scope.initialize(() async {
        await Future<void>.delayed(Duration.zero);
        Daemon.instance.follow(topics: {DaemonTopic.battery}, onChange: () => changes++);
      });

      // Act
      await scope.dispose();
      Daemon.instance.debugOverride(fakeDevice(10));
      await pumpEventQueue();

      // Assert
      expect(changes, 0);
    });

    test('dispose keeps a listen made out of the services', () async {
      // Arrange
      final heard = <DeviceBattery>[];
      await scope.initialize(() async {});
      final subscription = Daemon.instance.battery.stream.listen(heard.add);
      addTearDown(subscription.cancel);

      // Act
      await scope.dispose();
      Daemon.instance.debugOverride(fakeDevice(10));
      await pumpEventQueue();

      // Assert
      expect(heard, [fakeBattery(10)]);
    });
  });
}
