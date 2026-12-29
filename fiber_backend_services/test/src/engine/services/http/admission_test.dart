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
import 'package:fiber_backend_services/src/engine/services.dart';
import 'package:test/test.dart';

const _route = CountedRule(
  key: 'route',
  limit: 1,
  window: Duration(minutes: 1),
  penalty: Duration(seconds: 90),
  maxPenalty: Duration(minutes: 15),
  strikeMemory: Duration(hours: 1),
  isFailOpen: true,
);

void main() {
  test('lets a service with the secret in, recording it, then limits its address', () async {
    // Arrange
    final counter = RateCounter.memory();
    Future<AdmissionOutcome> call() => admit(
      counter: counter,
      caller: AdmittedCaller.service,
      isIdentified: false,
      address: '203.0.113.7',
      secret: 's3cret',
      presented: 's3cret',
      rule: _route,
    );

    // Act
    final first = await call();
    final second = await call();

    // Assert
    expect(first, isA<AdmissionPass>().having((pass) => pass.proven, 'proven', AdmittedCaller.service));
    expect(
      second,
      isA<AdmissionRefused>()
          .having((refused) => refused.isLimiterDown, 'unavailable', isFalse)
          .having((refused) => refused.retryAfter, 'retryAfter', const Duration(seconds: 90))
          .having((refused) => refused.message, 'message', 'Too many calls; try again later.'),
    );
    expect(counter.counts, {'route:ip:203.0.113.7': 2});
  });

  test('charges a wrong secret and blocks the address after twenty', () async {
    // Arrange
    final counter = RateCounter.memory();
    Future<AdmissionOutcome> call() => admit(
      counter: counter,
      caller: AdmittedCaller.service,
      isIdentified: false,
      address: '203.0.113.7',
      secret: 's3cret',
      presented: 'wrong',
    );

    // Act
    final outcomes = [for (var index = 0; index < 21; index++) await call()];

    // Assert
    expect(
      outcomes.first,
      isA<AdmissionUnauthenticated>().having(
        (refused) => refused.message,
        'message',
        'This route allows service callers only.',
      ),
    );
    expect(
      outcomes.last,
      isA<AdmissionRefused>().having(
        (refused) => refused.message,
        'message',
        'Too many failed proofs from this address; try again later.',
      ),
    );
  });

  test('admits a webhook in two calls around the check of its signature', () async {
    // Arrange
    final counter = RateCounter.memory();

    // Act
    final first = await admit(counter: counter, caller: AdmittedCaller.webhook, isIdentified: false);
    final verified = await admit(
      counter: counter,
      caller: AdmittedCaller.webhook,
      isIdentified: false,
      stage: AdmissionStage.verified,
    );
    final refused = await admit(
      counter: counter,
      caller: AdmittedCaller.webhook,
      isIdentified: false,
      stage: AdmissionStage.refused,
    );

    // Assert
    expect(first, isA<AdmissionVerify>());
    expect(verified, isA<AdmissionPass>().having((pass) => pass.proven, 'proven', AdmittedCaller.webhook));
    expect(refused, isA<AdmissionRethrow>());
    expect(counter.counts, {'unproven:ip:unknown': 1});
  });

  test('applies each step of the quota of failed proofs of an address', () async {
    // Arrange
    final counter = RateCounter.memory();

    // Act
    final reserved = await unprovenQuota(counter: counter, step: UnprovenQuotaStep.reserve, address: '::1');
    final counted = Map.of(counter.counts);
    await unprovenQuota(counter: counter, step: UnprovenQuotaStep.release, address: '::1');
    final blocked = await unprovenQuota(counter: counter, step: UnprovenQuotaStep.block, address: '::1');

    // Assert
    expect(reserved, isA<AdmissionPass>());
    expect(counted, {'unproven:ip:0:0:0:0::/64': 1});
    expect(blocked, isA<AdmissionPass>());
    expect(counter.counts, isEmpty);
  });
}
