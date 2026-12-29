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

/// The operations of `engine_services` this file calls.
abstract final class _Op {
  /// `TRUSTED_ORIGIN`.
  static const int trustedOrigin = 0x1080;
}

/// [entry], an origin a host trusts, in the form a browser writes it in
/// `Origin`, read by the engine's own rules, or null when it is not an
/// origin: `*`, `null`, a scheme other than `http` and `https`, a user, a
/// path other than `/`, a query or a fragment.
///
/// The engine answers the CORS of the origins of
/// `EngineSettings.corsOrigins` in this form; a host that checks an origin
/// itself, as one that guards a cookie against other sites does, brings
/// its list to it, so both trust the same pages.
///
/// ```dart
/// trustedOrigin('HTTPS://App.Example.com:443/'); // https://app.example.com
/// trustedOrigin('*'); // null
/// ```
String? trustedOrigin(String entry) => kitCall(
  op: _Op.trustedOrigin,
  write: (arguments) => arguments.text(entry),
).optionalText();
