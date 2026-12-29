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

part of '../wire.dart';

/// How much a line of the engine matters.
enum LogLevel {
  /// What a developer reads to follow a request.
  debug,

  /// What happened as it should, such as the access record of a request.
  info,

  /// Something a person should look at, the server still serving.
  warning,

  /// A request the server could not answer as it should.
  error,
}

/// A line the engine asks Dart to write in its log.
///
/// ```dart
/// // a route past its deadline
/// record.logger; // http
/// record.fields['deadlineMs']; // 30000
/// ```
final class LogRecord {
  /// How much the line matters.
  final LogLevel level;

  /// The logger: `http` for the engine, `http:access` for the access
  /// record of each request.
  final String logger;

  /// What happened, the same text every time it happens.
  final String message;

  /// What differs from one time to the next, a [String], an [int] or a
  /// [double] by name.
  final Map<String, Object> fields;

  /// A line of [level] in [logger] saying [message], with [fields].
  const LogRecord({required this.level, required this.logger, required this.message, required this.fields});
}

/// The line in [bytes], in the layout of `wire::log`.
///
/// Throws a [FormatException] for bytes that are cut short.
LogRecord readLog(Uint8List bytes) => _Reader(bytes).log();
