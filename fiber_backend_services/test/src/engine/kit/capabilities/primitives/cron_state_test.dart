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
  test('reads the texts of the state of the crons once', () {
    // Arrange
    final texts = cronStateTexts;

    // Act
    final messages = texts.skipMessages;

    // Assert
    expect(messages, hasLength(6));
    expect(messages.first, 'occurrence skipped, paused');
    expect(texts.statements.isPaused, r'SELECT paused FROM __cron_state__ WHERE name = $1::text');
    expect(texts.keep, const Duration(days: 400));
    expect(texts.pauseFor, const Duration(days: 3650));
  });

  test('writes a try as toIso8601String writes its instants', () {
    // Arrange
    final occurrence = DateTime.utc(2026, 12, 26, 3);
    final at = DateTime.utc(2026, 12, 26, 3, 0, 0, 1, 2);

    // Act
    final kept = cronTryEnded(occurrence: occurrence, attempt: 1, status: 1, startedAt: at, endedAt: at);

    // Assert
    expect(
      kept.json,
      '{"occurrence":"${occurrence.toIso8601String()}","attempt":1,"status":"succeeded",'
      '"started_at":"${at.toIso8601String()}","finished_at":"${at.toIso8601String()}","duration_ms":0}',
    );
  });

  test('writes a local instant without a zone, as toIso8601String does', () {
    // Arrange
    final local = DateTime(2026, 7, 1, 12, 30);

    // Act
    final kept = cronTryEnded(occurrence: local, attempt: 2, status: 2, startedAt: local, endedAt: local);

    // Assert
    expect(kept.json, contains('"occurrence":"${local.toIso8601String()}"'));
  });

  test('keeps the instant of a success only for a try that succeeded', () {
    // Arrange
    final start = DateTime.utc(2026);
    final end = start.add(const Duration(milliseconds: 1500));

    // Act
    final succeeded = cronTryEnded(occurrence: start, attempt: 1, status: 1, startedAt: start, endedAt: end);
    final failed = cronTryEnded(
      occurrence: start,
      attempt: 1,
      status: 2,
      startedAt: start,
      endedAt: end,
      error: 'StateError',
    );

    // Assert
    expect(succeeded.success, end.toIso8601String());
    expect(succeeded.json, contains('"duration_ms":1500}'));
    expect(failed.success, isNull);
    expect(failed.json, endsWith('"duration_ms":1500,"error":"StateError"}'));
  });

  test('reads back states in one call, an unreadable one with its reason', () {
    // Arrange
    final start = DateTime.utc(2026, 1, 2);
    final json =
        '{"occurrence":"${start.toIso8601String()}","attempt":3,"status":"running",'
        '"started_at":"${start.toIso8601String()}"}';

    // Act
    final states = readCronStates([
      CronStoredTexts(lastTry: json, lastSuccess: start.toIso8601String()),
      const CronStoredTexts(lastTry: '{', lastSuccess: null),
      const CronStoredTexts(lastTry: null, lastSuccess: null),
    ]);

    // Assert
    final read = states[0] as CronStateRead;
    expect(read.occurrence, start);
    expect(read.attempt, 3);
    expect(read.status, 0);
    expect(read.succeededAt, start);
    expect(states[1], isA<CronStateUnread>());
    expect((states[2] as CronStateRead).occurrence, isNull);
  });
}
