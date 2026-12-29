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
import 'package:meta/meta.dart';

/// The operations of `engine_kit::op` this file calls.
abstract final class _Op {
  /// `ENVIRONMENT_SEALED`.
  static const int sealed = 0x3201;
}

/// What the sealed file gives the environment of a server, as
/// [openSealedFile] reads it.
sealed class SealedFileReading {
  const SealedFileReading._();
}

/// Nothing: the file is for another environment, or its key is not set.
final class SealedFileNothing extends SealedFileReading {
  const SealedFileNothing._() : super._();
}

/// The values the file holds, opened.
@immutable
final class SealedFileValues extends SealedFileReading {
  /// The values, by variable, in the order of the file.
  final Map<String, String> values;

  const SealedFileValues._(this.values) : super._();
}

/// A file that is not JSON, or not the JSON of a sealed file.
@immutable
final class SealedFileMalformed extends SealedFileReading {
  /// What is wrong, without quoting the file.
  final String message;

  const SealedFileMalformed._(this.message) : super._();
}

/// A key that is not one.
@immutable
final class SealedFileBadKey extends SealedFileReading {
  /// The variable of the key, `SCRIBE_PRIVATE_KEY_<ENV>`.
  final String variable;

  /// What the key must be.
  final String expected;

  const SealedFileBadKey._({required this.variable, required this.expected}) : super._();
}

/// A value the key does not open.
@immutable
final class SealedFileUnsealed extends SealedFileReading {
  /// The variable whose value does not open.
  final String variable;

  /// The environment it was opened for.
  final String environment;

  const SealedFileUnsealed._({required this.variable, required this.environment}) : super._();
}

/// What the sealed file of text [file] gives a server whose variables, of
/// the process and of `.env`, are [variables].
///
/// The environment is `SCRIBE_ENVIRONMENT`, or the one the file names
/// when it is blank or unset; a file of another environment gives nothing.
/// Its key is `SCRIBE_PRIVATE_KEY_<ENV>`, the environment in upper case;
/// a key blank or unset gives nothing. Each value then opens, in the order
/// of the file, and the first that does not stops the reading.
///
/// ```dart
/// openSealedFile('{"environment": "production", "values": {}}', {'SCRIBE_ENVIRONMENT': 'staging'});
/// // SealedFileNothing
/// ```
SealedFileReading openSealedFile(String file, Map<String, String> variables) {
  final answer = kitCall(
    op: _Op.sealed,
    write: (arguments) {
      arguments
        ..text(file)
        ..u32(variables.length);
      for (final MapEntry(key: name, :value) in variables.entries) {
        arguments
          ..text(name)
          ..text(value);
      }
    },
  );
  return switch (answer.u8()) {
    0 => const SealedFileNothing._(),
    1 => SealedFileValues._({for (var left = answer.u32(); left > 0; left--) answer.text(): answer.text()}),
    2 => SealedFileMalformed._(answer.text()),
    3 => SealedFileBadKey._(variable: answer.text(), expected: answer.text()),
    _ => SealedFileUnsealed._(variable: answer.text(), environment: answer.text()),
  };
}
