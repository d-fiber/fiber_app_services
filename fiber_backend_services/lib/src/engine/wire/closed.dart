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

/// The code and the reason a socket closed with.
///
/// ```dart
/// final Close(:code, :reason) = await socket.done;
/// if (code == 1000) print('closed normally: $reason');
/// ```
@immutable
final class Close {
  /// The close code: 1000 for a normal close, 1006 when the connection
  /// ended without one.
  final int code;

  /// The reason, at most 123 bytes.
  final String reason;

  /// The close of [code] for [reason].
  const Close({required this.code, required this.reason});

  @override
  bool operator ==(Object other) => other is Close && other.code == code && other.reason == reason;

  @override
  int get hashCode => Object.hash(code, reason);

  @override
  String toString() => 'Close($code, $reason)';
}

/// The close of a socket in [bytes], in the layout of `wire::closed`: its
/// code and its reason.
///
/// Throws a [FormatException] for fewer than two bytes.
Close readClosed(Uint8List bytes) {
  if (bytes.length < 2) throw const FormatException('a close cut short');
  return Close(
    code: ByteData.sublistView(bytes).getUint16(0, Endian.little),
    reason: utf8.decode(Uint8List.sublistView(bytes, 2)),
  );
}
