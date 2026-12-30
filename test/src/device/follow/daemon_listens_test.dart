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
import 'package:fiber_app_services/src/device/follow/daemon_listens.dart';
import 'package:fiber_app_services/src/device/follow/daemon_subscription.dart';
import 'package:fiber_app_services/src/device/model/daemon_topic.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/daemon/fake_device_source.dart';

void main() {
  test('cancel ends a stream listened to in run, and the device stops following its part', () async {
    // Arrange
    final daemon = Daemon.withSource(source: FakeDeviceSource());
    final listens = DaemonListens();
    var isDone = false;
    await listens.run(() async => daemon.battery.stream.listen((_) {}, onDone: () => isDone = true));
    await pumpEventQueue();

    // Act
    listens.cancel();
    await pumpEventQueue();

    // Assert
    expect(isDone, isTrue);
    expect(daemon.followedTopics, isNot(contains(DaemonTopic.battery)));
  });

  test('cancel ends a follow made in run', () async {
    // Arrange
    final daemon = Daemon.withSource(source: FakeDeviceSource());
    final listens = DaemonListens();
    late final DaemonSubscription subscription;
    await listens.run(() async => subscription = daemon.follow(topics: {DaemonTopic.battery}, onChange: () {}));
    await pumpEventQueue();

    // Act
    listens.cancel();
    await pumpEventQueue();

    // Assert
    expect(subscription.isCancelled, isTrue);
    expect(daemon.followedTopics, isNot(contains(DaemonTopic.battery)));
  });

  test('a listen its listener cancelled is not ended again', () async {
    // Arrange
    final daemon = Daemon.withSource(source: FakeDeviceSource());
    final listens = DaemonListens();
    final kept = daemon.battery.stream.listen((_) {});
    addTearDown(kept.cancel);
    await listens.run(() async {
      final subscription = daemon.battery.stream.listen((_) {});
      await subscription.cancel();
    });

    // Act
    listens.cancel();
    await pumpEventQueue();

    // Assert
    expect(daemon.followedTopics, contains(DaemonTopic.battery));
  });

  test('a listen made out of run is kept', () async {
    // Arrange
    final daemon = Daemon.withSource(source: FakeDeviceSource());
    final listens = DaemonListens();
    var isDone = false;
    final subscription = daemon.battery.stream.listen((_) {}, onDone: () => isDone = true);
    addTearDown(subscription.cancel);

    // Act
    listens.cancel();
    await pumpEventQueue();

    // Assert
    expect(isDone, isFalse);
    expect(DaemonListens.current, isNull);
  });
}
