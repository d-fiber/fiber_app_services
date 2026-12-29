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
  /// `KEY_TEMPLATE_PARSE`.
  static const int parse = 0x1D01;

  /// `KEY_TEMPLATE_FILL`.
  static const int fill = 0x1D02;
}

/// A template of keys as [parseKeyTemplate] reads it: its [segments], those
/// of its parent first, and the names of its [parameters], in order.
///
/// ```dart
/// final template = parseKeyTemplate('avatars/{account}');
/// template.segments; // [avatars, {account}]
/// template.parameters; // [account]
/// ```
@immutable
final class KeyTemplateParts {
  /// The segments, literal or `{parameter}`.
  final List<String> segments;

  /// The names of the parameters.
  final List<String> parameters;

  /// The [segments] and [parameters] of a template.
  const KeyTemplateParts({required this.segments, required this.parameters});
}

/// The template of keys [source], under the segments [parent] of the
/// template it extends.
///
/// A literal segment is lower-case letters, digits, dashes and
/// underscores; a parameter is `{name}`, named once; the first segment is
/// a literal.
///
/// Throws an [ArgumentError] naming the segment at fault otherwise.
///
/// ```dart
/// parseKeyTemplate('files/{file}', parent: ['orgs', '{org}']).parameters;
/// // [org, file]
/// ```
KeyTemplateParts parseKeyTemplate(
  String source, {
  List<String> parent = const [],
}) {
  final answer = kitCall(
    op: _Op.parse,
    write: (arguments) => arguments
      ..text(source)
      ..texts(parent),
  );
  if (!answer.boolean()) {
    throw ArgumentError.value(source, 'template', answer.text());
  }
  return KeyTemplateParts(
    segments: List.unmodifiable(answer.texts()),
    parameters: List.unmodifiable(answer.texts()),
  );
}

/// The key [arguments] write in the template of [segments], or with
/// [isPrefix] the folder the first of them give, ending with `/`.
///
/// An argument is 1 to 200 letters, digits, dots, dashes, underscores or
/// tildes, neither `.` nor `..`.
///
/// Throws an [ArgumentError] when the number of arguments does not fit or
/// an argument is not one a segment takes.
///
/// ```dart
/// fillKeyTemplate(segments: ['avatars', '{account}'], arguments: ['ada']); // avatars/ada
/// fillKeyTemplate(segments: ['a', '{x}', '{y}'], arguments: ['1'], isPrefix: true); // a/1/
/// ```
String fillKeyTemplate({
  required List<String> segments,
  required List<String> arguments,
  bool isPrefix = false,
}) {
  final answer = kitCall(
    op: _Op.fill,
    write: (writer) => writer
      ..texts(segments)
      ..texts(arguments)
      ..u8(isPrefix ? 1 : 0),
  );
  return switch (answer.u8()) {
    0 => answer.text(),
    1 => throw ArgumentError(answer.text()),
    _ => throw ArgumentError.value(answer.text(), 'arguments', answer.text()),
  };
}
