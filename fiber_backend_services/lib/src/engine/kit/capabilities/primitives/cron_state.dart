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
import 'package:fiber_backend_services/src/engine/kit/call/codec.dart';

/// The operations of the state of the crons, by their number in the
/// contract.
abstract final class _Op {
  /// `CRON_TEXTS`.
  static const int texts = 0x3501;

  /// `CRON_TRY_ENDED`.
  static const int ended = 0x3502;

  /// `CRON_STATES_READ`.
  static const int read = 0x3503;
}

/// The statements a host runs on `__cron_state__`, each with its
/// parameters in order.
final class CronStateStatements {
  /// A try started: the name and the JSON of the try.
  final String started;

  /// A try ended: the name, the JSON of the try and the instant of its
  /// success, or null.
  final String ended;

  /// A pause: the name.
  final String pause;

  /// A pause lifted: the name.
  final String resume;

  /// Whether a cron is paused: the name; answers the column `paused`.
  final String isPaused;

  /// The states of crons: their names as a JSON array; answers `name`,
  /// `paused`, `last_try` and `last_success`.
  final String read;

  /// The six statements, as the kit gives them.
  const CronStateStatements({
    required this.started,
    required this.ended,
    required this.pause,
    required this.resume,
    required this.isPaused,
    required this.read,
  });
}

/// The fixed texts of the state of the crons, read from the kit once.
///
/// ```dart
/// final message = cronStateTexts.skipMessages[skip.index];
/// ```
final class CronStateTexts {
  /// The words of the journal for each reason an occurrence is skipped:
  /// paused, still running here, still running elsewhere, the lock not
  /// taken, a retry dropped, the pause not read.
  final List<String> skipMessages;

  /// The statements of `__cron_state__`.
  final CronStateStatements statements;

  /// How long the cache keeps the last try and the last success.
  final Duration keep;

  /// How long the cache keeps a pause.
  final Duration pauseFor;

  /// The texts the kit gives.
  const CronStateTexts({
    required this.skipMessages,
    required this.statements,
    required this.keep,
    required this.pauseFor,
  });
}

/// The fixed texts of the state of the crons, read from the kit once.
final CronStateTexts cronStateTexts = _readTexts();

CronStateTexts _readTexts() {
  final answer = kitCall(op: _Op.texts, write: (_) {});
  final skips = List<String>.unmodifiable(answer.texts());
  final statements = answer.texts();
  return CronStateTexts(
    skipMessages: skips,
    statements: CronStateStatements(
      started: statements[0],
      ended: statements[1],
      pause: statements[2],
      resume: statements[3],
      isPaused: statements[4],
      read: statements[5],
    ),
    keep: Duration(milliseconds: answer.i64()),
    pauseFor: Duration(milliseconds: answer.i64()),
  );
}

/// What a host keeps of a try that ended, as [cronTryEnded] answers it.
final class CronTryEndedTexts {
  /// The JSON of the try.
  final String json;

  /// The instant it ended, as `toIso8601String` writes it, when it
  /// succeeded; null otherwise.
  final String? success;

  /// The [json] of the try, and the instant of its [success].
  const CronTryEndedTexts({required this.json, required this.success});
}

/// What a host keeps of the try numbered [attempt] of [occurrence] that
/// ran from [startedAt] to [endedAt] and ended with the status numbered
/// [status] (0 running, 1 succeeded, 2 failed, 3 timed out), having thrown
/// an error of the type [error] if any, in one call of the kit.
///
/// ```dart
/// final kept = cronTryEnded(occurrence: o, attempt: 1, status: 1, startedAt: s, endedAt: e);
/// ```
CronTryEndedTexts cronTryEnded({
  required DateTime occurrence,
  required int attempt,
  required int status,
  required DateTime startedAt,
  required DateTime endedAt,
  String? error,
}) {
  final answer = kitCall(
    op: _Op.ended,
    write: (arguments) {
      _instant(arguments: arguments, instant: occurrence);
      arguments
        ..i64(attempt)
        ..u8(status);
      _instant(arguments: arguments, instant: startedAt);
      _instant(arguments: arguments, instant: endedAt);
      arguments.optionalText(error);
    },
  );
  return CronTryEndedTexts(json: answer.text(), success: answer.optionalText());
}

/// The texts a store kept for one cron: the JSON of its last try and the
/// instant of its last success, either null when never written.
final class CronStoredTexts {
  /// The JSON of the last try.
  final String? lastTry;

  /// The instant of the last success.
  final String? lastSuccess;

  /// The texts [lastTry] and [lastSuccess].
  const CronStoredTexts({required this.lastTry, required this.lastSuccess});
}

/// The state of one cron read back, as [readCronStates] answers it.
sealed class CronStateReading {
  const CronStateReading();
}

/// A state read: each field of the last try, null when absent.
final class CronStateRead extends CronStateReading {
  /// The occurrence of the last try.
  final DateTime? occurrence;

  /// The number of the last try.
  final int? attempt;

  /// The status of the last try, numbered as [cronTryEnded] numbers it.
  final int? status;

  /// When the last try started.
  final DateTime? startedAt;

  /// When the last try finished.
  final DateTime? finishedAt;

  /// How long the last try ran, in milliseconds.
  final int? durationMs;

  /// The type of the error the last try threw.
  final String? error;

  /// When the cron last succeeded.
  final DateTime? succeededAt;

  /// The fields read.
  const CronStateRead({
    required this.occurrence,
    required this.attempt,
    required this.status,
    required this.startedAt,
    required this.finishedAt,
    required this.durationMs,
    required this.error,
    required this.succeededAt,
  });
}

/// A state that cannot be read, for [reason]: a host logs it and starts
/// from an empty state.
final class CronStateUnread extends CronStateReading {
  /// Why, as the kit words it.
  final String reason;

  /// A state unread for [reason].
  const CronStateUnread(this.reason);
}

/// The states [stored] hold, in their order, in one call of the kit: the
/// instants read as `DateTime.parse` reads them, a time without a zone in
/// the local time.
///
/// ```dart
/// final states = readCronStates([CronStoredTexts(lastTry: lastTry, lastSuccess: lastSuccess)]);
/// ```
List<CronStateReading> readCronStates(List<CronStoredTexts> stored) {
  final answer = kitCall(
    op: _Op.read,
    write: (arguments) {
      arguments.u32(stored.length);
      for (final texts in stored) {
        arguments
          ..optionalText(texts.lastTry)
          ..optionalText(texts.lastSuccess);
      }
    },
  );
  return [for (var left = answer.u32(); left > 0; left--) _reading(answer)];
}

/// The next state of [answer]; a local time out of the range of a
/// [DateTime] makes the state unread, as `DateTime.parse` would throw.
CronStateReading _reading(KitReader answer) {
  if (answer.u8() == 1) return CronStateUnread(answer.text());
  final occurrence = _readInstant(answer);
  final attempt = answer.boolean() ? answer.i64() : null;
  final status = answer.boolean() ? answer.u8() : null;
  final startedAt = _readInstant(answer);
  final finishedAt = _readInstant(answer);
  final durationMs = answer.boolean() ? answer.i64() : null;
  final error = _readUnits(answer);
  final succeededAt = _readInstant(answer);
  try {
    return CronStateRead(
      occurrence: occurrence?.placed(),
      attempt: attempt,
      status: status,
      startedAt: startedAt?.placed(),
      finishedAt: finishedAt?.placed(),
      durationMs: durationMs,
      error: error,
      succeededAt: succeededAt?.placed(),
    );
  } on Object catch (failure) {
    return CronStateUnread('$failure');
  }
}

/// An instant as the kit answers it: microseconds in UTC, or the parts
/// of a time without a zone.
final class _Instant {
  /// The year, month, day, hour, minute, second, millisecond and
  /// microsecond of a local time, or null in UTC.
  final List<int>? parts;

  /// The microseconds since the epoch of an instant in UTC.
  final int utcUs;

  const _Instant({required this.parts, required this.utcUs});

  /// The [DateTime] it names, a local time placed in the local zone.
  DateTime placed() => switch (parts) {
    null => DateTime.fromMicrosecondsSinceEpoch(utcUs, isUtc: true),
    final p => DateTime(p[0], p[1], p[2], p[3], p[4], p[5], p[6], p[7]),
  };
}

/// The next instant of [answer]: none, an instant in UTC, or the parts of
/// a local time.
_Instant? _readInstant(KitReader answer) => switch (answer.u8()) {
  0 => null,
  1 => _Instant(parts: null, utcUs: answer.i64()),
  _ => _Instant(parts: [for (var left = answer.u32(); left > 0; left--) answer.i64()], utcUs: 0),
};

/// Writes [instant]: its microseconds since the epoch, then its wall
/// clock as if it were UTC when it is a local time.
void _instant({required KitWriter arguments, required DateTime instant}) {
  arguments.i64(instant.microsecondsSinceEpoch);
  if (instant.isUtc) {
    arguments.u8(0);
  } else {
    arguments
      ..u8(1)
      ..i64(instant.microsecondsSinceEpoch + instant.timeZoneOffset.inMicroseconds);
  }
}

/// A text the kit answers as `u8` 0 none, 1 then a text, or 2 then its
/// UTF-16 code units, which keep a lone surrogate a text cannot carry.
String? _readUnits(KitReader answer) => switch (answer.u8()) {
  0 => null,
  1 => answer.text(),
  _ => String.fromCharCodes([for (var left = answer.u32(); left > 0; left--) answer.u32()]),
};
