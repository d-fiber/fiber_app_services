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

import 'package:fiber_app_services/fiber_app_services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../support/jobs/jobs_bed.dart';
import '../../../../support/jobs/tasks/scripted_task.dart';
import '../../../../support/jobs/tasks/scripts.dart';

void main() {
  test('pause and resume of a service stop and start the queue', () async {
    // Arrange
    await JobsBed.start();
    const jobs = JobsWriter();

    // Act
    jobs.pause();
    final isPausedThen = jobs.isPaused;
    jobs.resume();

    // Assert
    expect(isPausedThen, isTrue);
    expect(jobs.isPaused, isFalse);
  });

  test('the reads of a service give the jobs of the queue', () async {
    // Arrange
    await JobsBed.start();
    const jobs = JobsWriter();
    Scripts.on(label: 'a', script: (_) async => const JobOutcome.done());

    // Act
    final id = await Jobs.enqueue(
      task: const ScriptedTask(label: 'a', unique: JobKey('a')),
    );
    await Jobs.idle;

    // Assert
    expect(jobs.key(id).value?.state, JobState.done);
    expect(jobs.latest(const JobKey('a')).value?.id, id);
    expect(jobs.attempts(id).value, hasLength(1));
    expect(jobs.done.count.value, 1);
    expect(jobs.state(JobState.done).count.value, 1);
    expect(jobs.pending.count.value, 0);
    expect(jobs.running.count.value, 0);
    expect(jobs.failed.count.value, 0);
    expect(jobs.cancelled.count.value, 0);
  });

  test('a service cancels a job, then runs it again', () async {
    // Arrange
    await JobsBed.start();
    const jobs = JobsWriter();
    jobs.pause();
    final id = await Jobs.enqueue(task: const ScriptedTask(label: 'b'));

    // Act
    final isCancelled = await jobs.cancel(id);
    await jobs.retry(id);

    // Assert
    expect(isCancelled, isTrue);
    expect(jobs.key(id).value?.state, JobState.queued);
  });
}
