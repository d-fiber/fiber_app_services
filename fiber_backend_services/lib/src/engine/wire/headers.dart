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

/// One header field of a request or a response: a [name] and one
/// [value], a header repeated once per value.
///
/// The engine reads the fields of a request in this shape, names
/// lowercase, and takes the fields of an answer in it, in the order they
/// are sent.
///
/// ```dart
/// exchange.respond(200, headers: const [HeaderField(name: 'content-type', value: 'text/plain')]);
/// ```
@immutable
final class HeaderField {
  /// The name of the field, lowercase in a request.
  final String name;

  /// The value of the field.
  final String value;

  /// The field [name] with its [value].
  const HeaderField({required this.name, required this.value});

  @override
  bool operator ==(Object other) => other is HeaderField && other.name == name && other.value == value;

  @override
  int get hashCode => Object.hash(name, value);

  @override
  String toString() => '$name: $value';
}

/// A header field as the bytes the engine writes: its name and its value
/// in UTF-8.
final class _EncodedField {
  /// The name, in UTF-8.
  final Uint8List name;

  /// The value, in UTF-8.
  final Uint8List value;

  const _EncodedField({required this.name, required this.value});
}

/// The bytes of [headers], in the layout `wire::headers` reads: a `u16`
/// count, then each name and value as texts.
///
/// The names and values go as they are: the engine checks them before it
/// writes anything, and answers 500 instead, the name of the header in its
/// log and never its value, for a name that is not a token, a header that
/// frames the message, or a value holding anything but visible ASCII,
/// spaces and tabs (a line break copied from a request would split the
/// response, and a letter such as `é` is read differently by every
/// client).
///
/// Throws an [ArgumentError] for more than 65 535 headers, which the
/// layout cannot count and no response carries.
///
/// ```dart
/// writeHeaders(const [HeaderField(name: 'x-name', value: 'café')]); // the engine answers 500
/// ```
Uint8List writeHeaders(List<HeaderField> headers) {
  if (headers.length > 0xFFFF) {
    throw ArgumentError.value(headers.length, 'headers', 'too many');
  }
  final encoded = headers
      .map((field) => _EncodedField(name: utf8.encode(field.name), value: utf8.encode(field.value)))
      .toList();
  var size = 2;
  for (final field in encoded) {
    size += 8 + field.name.length + field.value.length;
  }
  final bytes = Uint8List(size);
  final data = ByteData.sublistView(bytes)..setUint16(0, headers.length, Endian.little);
  var at = 2;
  for (final field in encoded) {
    final name = field.name;
    final value = field.value;
    data.setUint32(at, name.length, Endian.little);
    bytes.setAll(at + 4, name);
    at += 4 + name.length;
    data.setUint32(at, value.length, Endian.little);
    bytes.setAll(at + 4, value);
    at += 4 + value.length;
  }
  return bytes;
}
