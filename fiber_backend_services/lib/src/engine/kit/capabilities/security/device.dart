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

/// The trust of the devices of an account, as the kit decides it, the same
/// in every language: how a device stands when it signs in, and the token
/// a new trust hands to its client.
///
/// A device is trusted strictly before the end its row keeps. Its token is
/// the only secret, whose row keeps only the SHA-256, compared in constant
/// time; a known device presented without its token, or with another, was
/// named by someone else. Times keep their microseconds, as Postgres keeps
/// them.
///
/// ```dart
/// final trust = newDeviceTrust(DateTime.now());
/// // write trust.tokenHash and trust.trustedUntil in the row, hand trust.token to the client
/// deviceStanding(now: DateTime.now(), stored: StoredDevice(tokenHash: trust.tokenHash, trustedUntil: trust.trustedUntil), token: trust.token);
/// // DeviceStanding.trusted
/// ```
library;

import 'package:fiber_backend_services/src/engine/kit/call/call.dart';
import 'package:meta/meta.dart';

/// The numbers of the operations of the devices.
abstract final class _Op {
  /// Judges how a device stands.
  static const int standing = 0x2D01;

  /// Draws a new trust.
  static const int trust = 0x2D02;
}

/// How a device stands for the account it signs in to.
enum DeviceStanding {
  /// A device the account trusts, whose token matched.
  trusted,

  /// A device the account never trusted, or whose trust ran out.
  unknown,

  /// A device the account knows, presented without its token or with
  /// another.
  impersonated,
}

/// A device as its row keeps it.
@immutable
final class StoredDevice {
  /// The SHA-256 of its token, in lower-case hexadecimal.
  final String tokenHash;

  /// Until when it is trusted.
  final DateTime trustedUntil;

  /// The device whose token has the SHA-256 [tokenHash], trusted until
  /// [trustedUntil].
  const StoredDevice({required this.tokenHash, required this.trustedUntil});
}

/// A new trust: the token for the client, the digest for the row, and the
/// end of the trust.
@immutable
final class DeviceTrust {
  /// The token to hand to the client, never stored.
  final String token;

  /// Its SHA-256, in lower-case hexadecimal.
  final String tokenHash;

  /// Until when the device is trusted.
  final DateTime trustedUntil;

  /// The trust whose token is [token], of SHA-256 [tokenHash], until
  /// [trustedUntil].
  const DeviceTrust({required this.token, required this.tokenHash, required this.trustedUntil});
}

/// How the device [stored], or null when the account does not know it,
/// stands at [now] with the [token] presented.
DeviceStanding deviceStanding({required DateTime now, required StoredDevice? stored, required String? token}) =>
    DeviceStanding.values[kitCall(
      op: _Op.standing,
      write: (arguments) {
        arguments.i64(now.microsecondsSinceEpoch);
        if (stored == null) {
          arguments.u8(0);
        } else {
          arguments
            ..u8(1)
            ..text(stored.tokenHash)
            ..i64(stored.trustedUntil.microsecondsSinceEpoch);
        }
        arguments.optionalText(token);
      },
    ).u8()];

/// A new trust given at [now]: a token of 32 bytes of the system, its
/// digest, and the end of the trust, `devices.trust_window_ms` later.
DeviceTrust newDeviceTrust(DateTime now) {
  final answer = kitCall(op: _Op.trust, write: (arguments) => arguments.i64(now.microsecondsSinceEpoch));
  return DeviceTrust(
    token: answer.text(),
    tokenHash: answer.text(),
    trustedUntil: DateTime.fromMicrosecondsSinceEpoch(answer.i64(), isUtc: true),
  );
}
