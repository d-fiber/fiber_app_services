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

/// The operations of `engine_kit::op` this file calls.
abstract final class _Op {
  /// `POLICY_TABLE`.
  static const int table = 0x2101;

  /// `JOB_VERDICT`.
  static const int jobVerdict = 0x2110;

  /// `SERIALIZABLE_RETRY`.
  static const int serializableRetry = 0x2120;
}

/// The fixed values of the background work of scribe, by name: a duration
/// in milliseconds for a name that ends in `_ms`, a count otherwise.
///
/// The kit holds them, so every host waits, tries, leases and batches the
/// same. Read them once and keep them: each call crosses to the kit.
///
/// ```dart
/// final policy = policyTable();
/// Duration(milliseconds: policy['reactions.interval_ms']!); // 500 ms
/// ```
Map<String, int> policyTable() {
  final answer = kitCall(op: _Op.table, write: (_) {});
  return Map.unmodifiable({
    for (var count = answer.u32(); count > 0; count--) answer.text(): answer.i64(),
  });
}

/// What happened to a job, which [jobVerdict] decides on.
sealed class JobCase {
  /// A case of a job.
  const JobCase();
}

/// The handler of a job threw.
final class JobFailedCase extends JobCase {
  /// The wait the project chose.
  final Duration? chosen;

  /// A failure, with the wait [chosen] by the `retryWhen` of the project,
  /// null when it chose none or failed.
  const JobFailedCase({this.chosen});
}

/// The handler of a job discarded it.
final class JobDiscardedCase extends JobCase {
  /// A discard.
  const JobDiscardedCase();
}

/// The handler of a job snoozed it.
final class JobSnoozedCase extends JobCase {
  /// The wait the handler asked for.
  final Duration delay;

  /// A snooze of [delay].
  const JobSnoozedCase(this.delay);
}

/// A job is sealed under a key this instance does not hold.
final class JobUnopenedCase extends JobCase {
  /// The wait the project chose.
  final Duration? chosen;

  /// A job not opened, with the wait [chosen] as for [JobFailedCase].
  const JobUnopenedCase({this.chosen});
}

/// The rate limit of the queue of a job could not be read.
final class JobLimitUnreadableCase extends JobCase {
  /// A limit not read.
  const JobLimitUnreadableCase();
}

/// The rate limit of a job holds it back.
final class JobThrottledCase extends JobCase {
  /// The wait until the limit comes back.
  final Duration wait;

  /// Whether every job of the queue counts in one bucket.
  final bool isOneBucket;

  /// A job held back for [wait], the queue with it when [isOneBucket].
  const JobThrottledCase({required this.wait, required this.isOneBucket});
}

/// The line a verdict on a job is logged with.
final class JobVerdictLine {
  /// `warning` or `error`.
  final String severity;

  /// The message of the line.
  final String message;

  /// Whether the line carries the wait, as `retry_in_ms`.
  final bool isWithWait;

  /// A line of [severity] with [message], carrying the wait when
  /// [isWithWait].
  const JobVerdictLine({required this.severity, required this.message, required this.isWithWait});
}

/// The end of a job, as [jobVerdict] answers it: parked at [attempt] for
/// [delay], or buried for [reason].
final class JobVerdict {
  /// Whether the job is parked rather than buried.
  final bool isParked;

  /// The attempt a parked job runs at next, 0 for a buried one.
  final int attempt;

  /// The wait before a parked job runs, zero for a buried one.
  final Duration delay;

  /// Why a buried job is buried, empty for a parked one.
  final String reason;

  /// Whether the queue receives nothing more until the parking is over.
  final bool isHoldingQueue;

  /// The line to log, or null for a quiet verdict.
  final JobVerdictLine? line;

  /// A verdict of its parts.
  const JobVerdict({
    required this.isParked,
    required this.attempt,
    required this.delay,
    required this.reason,
    required this.isHoldingQueue,
    required this.line,
  });
}

/// The verdict on a job in [jobCase] at [attempt], the attempt of its
/// envelope plus the redeliveries its broker counted, for a queue that
/// tries a failed job again [retries] times, waiting from [first] up to
/// [max].
///
/// ```dart
/// final verdict = jobVerdict(
///   const JobFailedCase(),
///   attempt: 2,
///   retries: 5,
///   first: const Duration(seconds: 1),
///   max: const Duration(minutes: 5),
/// );
/// verdict.attempt; // 3
/// ```
JobVerdict jobVerdict(
  JobCase jobCase, {
  required int attempt,
  required int retries,
  required Duration first,
  required Duration max,
}) {
  final answer = kitCall(
    op: _Op.jobVerdict,
    write: (arguments) {
      void chosen(Duration? wait) {
        if (wait == null) {
          arguments.u8(0);
        } else {
          arguments
            ..u8(1)
            ..i64(wait.inMilliseconds);
        }
      }

      switch (jobCase) {
        case JobFailedCase():
          arguments.u8(0);
          chosen(jobCase.chosen);
        case JobDiscardedCase():
          arguments.u8(1);
        case JobSnoozedCase(:final delay):
          arguments
            ..u8(2)
            ..i64(delay.inMilliseconds);
        case JobUnopenedCase():
          arguments.u8(3);
          chosen(jobCase.chosen);
        case JobLimitUnreadableCase():
          arguments.u8(4);
        case JobThrottledCase(:final wait, :final isOneBucket):
          arguments
            ..u8(5)
            ..i64(wait.inMilliseconds)
            ..u8(isOneBucket ? 1 : 0);
      }
      arguments
        ..i64(attempt)
        ..i64(retries)
        ..i64(first.inMicroseconds)
        ..i64(max.inMicroseconds);
    },
  );
  final isParked = answer.u8() == 0;
  final next = isParked ? answer.i64() : 0;
  final delay = isParked ? Duration(milliseconds: answer.i64()) : Duration.zero;
  final reason = isParked ? '' : answer.text();
  final isHoldingQueue = answer.boolean();
  final line = answer.boolean()
      ? JobVerdictLine(severity: answer.text(), message: answer.text(), isWithWait: answer.boolean())
      : null;
  return JobVerdict(
    isParked: isParked,
    attempt: next,
    delay: delay,
    reason: reason,
    isHoldingQueue: isHoldingQueue,
    line: line,
  );
}

/// The wait before a serializable transaction that Postgres refused with
/// [code], its SQLSTATE, on [attempt] from 1 runs again, or null when the
/// failure must come out.
///
/// ```dart
/// serializableRetry(code: '40001', attempt: 1); // between 5 and 25 ms
/// serializableRetry(code: '23505', attempt: 1); // null
/// ```
Duration? serializableRetry({required String code, required int attempt}) {
  final answer = kitCall(
    op: _Op.serializableRetry,
    write: (arguments) => arguments
      ..text(code)
      ..i64(attempt),
  );
  return answer.boolean() ? Duration(milliseconds: answer.i64()) : null;
}
