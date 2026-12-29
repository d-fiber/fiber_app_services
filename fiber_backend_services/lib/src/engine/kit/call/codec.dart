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

import 'dart:convert';
import 'dart:typed_data';

/// A writer of the arguments of a call of the kit, in the layout of
/// `engine_kit::codec`: little-endian numbers, a text or bytes behind a
/// `u32` length, an optional value behind a marker byte.
///
/// ```dart
/// final arguments = (KitWriter()..text('orders.token')..u64(7)).finish();
/// ```
final class KitWriter {
  /// The pieces written so far, kept without a copy until [finish] joins
  /// them, so that a file of megabytes passed to [bytes] is copied once,
  /// into the arguments; each number gets a piece of its own.
  final BytesBuilder _bytes = BytesBuilder(copy: false);

  /// Appends the byte [value].
  void u8(int value) => _bytes.addByte(value);

  /// Appends the `u32` [value].
  void u32(int value) => _bytes.add(
    (ByteData(4)..setUint32(0, value, Endian.little)).buffer.asUint8List(),
  );

  /// Appends the `u64` [value], a handle or a count.
  void u64(int value) => _bytes.add(
    (ByteData(8)..setUint64(0, value, Endian.little)).buffer.asUint8List(),
  );

  /// Appends the `i64` [value].
  void i64(int value) => _bytes.add(
    (ByteData(8)..setInt64(0, value, Endian.little)).buffer.asUint8List(),
  );

  /// Appends the `f64` [value].
  void f64(double value) => _bytes.add(
    (ByteData(8)..setFloat64(0, value, Endian.little)).buffer.asUint8List(),
  );

  /// Appends [value] with its length.
  ///
  /// [value] is not copied until [finish], so it must not change before
  /// the call it is written for.
  void bytes(List<int> value) {
    u32(value.length);
    _bytes.add(value);
  }

  /// Appends the UTF-8 of [value] with its length.
  void text(String value) => bytes(utf8.encode(value));

  /// Appends [value] behind its presence marker.
  void optionalText(String? value) {
    if (value == null) {
      u8(0);
    } else {
      u8(1);
      text(value);
    }
  }

  /// Appends a list of texts: a `u32` count, then each text.
  void texts(Iterable<String> values) {
    final list = values.toList();
    u32(list.length);
    list.forEach(text);
  }

  /// Adds [written], the bytes of another writer, as they are.
  void append(Uint8List written) => _bytes.add(written);

  /// The bytes written.
  Uint8List finish() => _bytes.takeBytes();
}

/// A reader of the answer of a call of the kit, which refuses to read past
/// its bytes.
///
/// ```dart
/// final reader = KitReader(answer);
/// final handle = reader.u64();
/// reader.end();
/// ```
final class KitReader {
  /// The bytes.
  final Uint8List _bytes;

  /// The bytes as numbers.
  final ByteData _data;

  /// Where the next read starts.
  var _at = 0;

  /// A reader at the start of [_bytes].
  KitReader(this._bytes) : _data = ByteData.sublistView(_bytes);

  /// Checks that [length] more bytes remain.
  ///
  /// Throws a [FormatException], which only a kit of another commit than
  /// this binding would cause.
  void _need(int length) {
    if (_at + length > _bytes.length) {
      throw const FormatException('the answer of the kit is cut short');
    }
  }

  /// The next byte.
  int u8() {
    _need(1);
    return _data.getUint8(_at++);
  }

  /// The next byte as a boolean.
  bool boolean() => u8() == 1;

  /// The next `u32`.
  int u32() {
    _need(4);
    final value = _data.getUint32(_at, Endian.little);
    _at += 4;
    return value;
  }

  /// The next `u64`.
  int u64() {
    _need(8);
    final value = _data.getUint64(_at, Endian.little);
    _at += 8;
    return value;
  }

  /// The next `i64`.
  int i64() {
    _need(8);
    final value = _data.getInt64(_at, Endian.little);
    _at += 8;
    return value;
  }

  /// The next `f64`.
  double f64() {
    _need(8);
    final value = _data.getFloat64(_at, Endian.little);
    _at += 8;
    return value;
  }

  /// The next length-prefixed bytes, a copy that outlives the answer.
  Uint8List bytes() {
    final length = u32();
    _need(length);
    final value = Uint8List.fromList(
      Uint8List.sublistView(_bytes, _at, _at + length),
    );
    _at += length;
    return value;
  }

  /// The next length-prefixed bytes, a view of the answer rather than a
  /// copy, for an answer that is mostly these bytes, such as a cleaned
  /// file of megabytes; the view keeps the whole answer alive.
  Uint8List bytesInPlace() {
    final length = u32();
    _need(length);
    final value = Uint8List.sublistView(_bytes, _at, _at + length);
    _at += length;
    return value;
  }

  /// The next text.
  String text() {
    final length = u32();
    _need(length);
    final value = utf8.decode(Uint8List.sublistView(_bytes, _at, _at + length));
    _at += length;
    return value;
  }

  /// The next optional text, null when its marker says absent.
  String? optionalText() => boolean() ? text() : null;

  /// The next list of texts: a `u32` count, then each text.
  List<String> texts() => [for (var left = u32(); left > 0; left--) text()];

  /// Checks that every byte was read.
  ///
  /// Throws a [FormatException] otherwise.
  void end() {
    if (_at != _bytes.length) {
      throw const FormatException('bytes are left after the answer of the kit');
    }
  }
}
