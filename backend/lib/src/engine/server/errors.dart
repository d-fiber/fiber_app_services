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

part of '../server.dart';

/// Why a server does not start: its configuration, its routes, its
/// address, its certificate, or a library of another layout.
final class EngineStartError implements Exception {
  /// The failure the engine described as [message].
  const EngineStartError(this.message);

  /// What the engine said, which never repeats a secret of the
  /// configuration.
  final String message;

  @override
  String toString() => 'EngineStartError: $message';
}

/// Why a body cannot be read whole.
enum BodyErrorReason {
  /// The body grew past the bound of its route.
  tooLarge,

  /// The body did not arrive within the time of its route.
  timedOut,

  /// The connection broke, or the client sent bytes HTTP does not read.
  broken;

  /// The reason the engine numbers [code], [broken] for a number it does
  /// not give.
  static BodyErrorReason of(int code) => switch (code) {
    1 => tooLarge,
    2 => timedOut,
    _ => broken,
  };
}

/// The failure of a body that cannot be read whole.
///
/// ```dart
/// try {
///   await request.readBody();
/// } on EngineBodyError catch (error) {
///   if (error.reason == BodyErrorReason.tooLarge) request.respond(413);
/// }
/// ```
final class EngineBodyError implements Exception {
  /// The failure of a body for [reason].
  const EngineBodyError._(this.reason);

  /// Why the body cannot be read whole.
  final BodyErrorReason reason;

  @override
  String toString() => 'EngineBodyError: ${reason.name}';
}

/// The failure of a body on a request that is over: a write on a streamed
/// answer whose client went away, a read of a body the engine no longer
/// holds since the request was answered, or either once the server
/// stopped, so a route that produces or reads a long body stops.
final class EngineClosedError implements Exception {
  /// The failure of a body on a request that is over.
  const EngineClosedError._();

  @override
  String toString() =>
      'EngineClosedError: the body of a request that is over, its client gone, '
      'its answer given or its server stopped';
}
