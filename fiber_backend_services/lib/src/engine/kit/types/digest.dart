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

import 'dart:typed_data';

import 'package:fiber_backend_services/src/engine/kit/call/call.dart';

/// The operations of `engine_kit::op` this file calls.
abstract final class _Op {
  /// `SHA256`.
  static const int sha256 = 0x1C40;

  /// `HMAC_SHA256`.
  static const int hmacSha256 = 0x1C41;

  /// `HMAC_SHA256_HEX`.
  static const int hmacSha256Hex = 0x1C42;

  /// `SHA256_START`.
  static const int streamStart = 0x1C43;

  /// `SHA256_ADD`.
  static const int streamAdd = 0x1C44;

  /// `SHA256_FINISH`.
  static const int streamFinish = 0x1C45;
}

/// The SHA-256 of [bytes], 32 bytes.
///
/// It blocks the calling isolate for as long as the hash takes, about half
/// a millisecond a mebibyte; `sha256Hex` gives it in hexadecimal.
///
/// ```dart
/// sha256Digest(utf8.encode('abc')).length; // 32
/// ```
Uint8List sha256Digest(List<int> bytes) =>
    kitCall(op: _Op.sha256, write: (arguments) => arguments.bytes(bytes)).bytes();

/// The HMAC-SHA256 of [message] keyed with [key], 32 bytes (RFC 2104).
///
/// ```dart
/// hmacSha256(message: utf8.encode('text'), key: utf8.encode('key')).length; // 32
/// ```
Uint8List hmacSha256({required List<int> message, required List<int> key}) => kitCall(
  op: _Op.hmacSha256,
  write: (arguments) => arguments
    ..bytes(key)
    ..bytes(message),
).bytes();

/// The HMAC-SHA256 of [message] keyed with [key], in lower-case
/// hexadecimal.
///
/// ```dart
/// hmacSha256Hex(message: utf8.encode('what do ya want for nothing?'), key: utf8.encode('Jefe'));
/// // '5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843'
/// ```
String hmacSha256Hex({required List<int> message, required List<int> key}) => kitCall(
  op: _Op.hmacSha256Hex,
  write: (arguments) => arguments
    ..bytes(key)
    ..bytes(message),
).text();

/// A SHA-256 over bytes that arrive in parts, such as the body of an
/// upload, computed without holding them whole.
///
/// The hash lives in the kit; [finish] and [close] release it, and so does
/// the collection of this object.
///
/// ```dart
/// final hash = Sha256Stream();
/// try {
///   await for (final chunk in body) {
///     hash.add(chunk);
///   }
///   final checksum = hash.finish();
/// } finally {
///   hash.close();
/// }
/// ```
final class Sha256Stream {
  /// The handle of the hash in the kit.
  final int _handle;

  /// Whether the hash was released.
  bool _isClosed = false;

  /// A hash over no bytes yet.
  factory Sha256Stream() => Sha256Stream._(kitCall(op: _Op.streamStart, write: (_) {}).u64());

  /// A hash on the hash of [_handle] in the kit.
  Sha256Stream._(this._handle) {
    kitHandles.attach(this, _handle);
  }

  /// Adds [bytes], the next part.
  ///
  /// Throws a [StateError] once the hash is closed.
  void add(List<int> bytes) => kitCall(
    op: _Op.streamAdd,
    write: (arguments) => arguments
      ..u64(_open)
      ..bytes(bytes),
  );

  /// The SHA-256 of every part added, in lower-case hexadecimal; the hash
  /// is then released.
  ///
  /// Throws a [StateError] once the hash is closed.
  String finish() {
    final digest = kitCall(op: _Op.streamFinish, write: (arguments) => arguments.u64(_open)).text();
    _isClosed = true;
    return digest;
  }

  /// Releases the hash in the kit; later calls do nothing.
  void close() {
    if (_isClosed) return;
    _isClosed = true;
    kitRelease(_handle);
  }

  /// The handle of a hash still open.
  ///
  /// Throws a [StateError] once it is closed.
  int get _open {
    if (_isClosed) throw StateError('The hash is closed.');
    return _handle;
  }
}
