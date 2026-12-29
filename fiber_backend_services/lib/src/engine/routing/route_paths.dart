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
  /// `ROUTE_NAMES`.
  static const int names = 0x1070;

  /// `ROUTE_TABLE`.
  static const int table = 0x1071;

  /// `ROUTE_FIND`.
  static const int find = 0x1072;
}

/// The names of the parameters of the route [pattern], in the order of its
/// path, read by the engine's own rules.
///
/// Throws an [ArgumentError] naming the fault when the engine refuses
/// [pattern]: it does not start with `/`, a `<` or a `>` lacks its pair, a
/// name is not one or appears twice, or an expression does not compile or
/// captures a group.
///
/// ```dart
/// routePatternNames('/users/<id>/posts/<post|[0-9]+>'); // [id, post]
/// ```
List<String> routePatternNames(String pattern) => _refusing(
  value: pattern,
  call: () => kitCall(op: _Op.names, write: (arguments) => arguments.text(pattern)).texts(),
);

/// The patterns of a host's routes, matched by their path alone as the
/// engine matches them.
///
/// A host routes most requests through the engine, but some never pass
/// through it, such as those of its tests; this table matches those with
/// the engine's compiled patterns, so a route answers the same paths
/// whichever way a request came. A pattern without parameters is found
/// first, then the others in the order given; the method stays with the
/// host.
///
/// ```dart
/// final paths = RoutePaths(['/users/<id>', '/users/me']);
/// paths.find('/users/me'); // (rank: 1, values: [])
/// paths.find('/users/ada'); // (rank: 0, values: [ada])
/// paths.find('/teams'); // null
/// ```
final class RoutePaths {
  /// The number of the table in Rust.
  final int _handle;

  /// The table of [patterns].
  ///
  /// Throws an [ArgumentError] naming the fault of the first pattern the
  /// engine refuses, or of one given twice.
  RoutePaths(List<String> patterns)
    : _handle = _refusing(
        value: patterns,
        call: () => kitCall(
          op: _Op.table,
          write: (arguments) => arguments.texts(patterns),
        ).u64(),
      ) {
    kitHandles.attach(this, _handle);
  }

  /// The rank of the pattern [path] matches and the values of its
  /// parameters, in the order of the pattern and still percent-encoded, or
  /// null.
  ///
  /// ```dart
  /// final match = RoutePaths(['/todos/<id>']).find('/todos/7');
  /// match?.rank; // 0
  /// match?.values; // [7]
  /// ```
  RouteMatch? find(String path) {
    final answer = kitCall(
      op: _Op.find,
      write: (arguments) => arguments
        ..u64(_handle)
        ..text(path),
    );
    if (!answer.boolean()) return null;
    return RouteMatch(rank: answer.u32(), values: answer.texts());
  }
}

/// The pattern a path matches among [RoutePaths]: its [rank] and the
/// [values] of its parameters.
///
/// ```dart
/// if (paths.find(path) case final match?) routes[match.rank];
/// ```
final class RouteMatch {
  /// The rank of the pattern, its position in the patterns of [RoutePaths].
  final int rank;

  /// The values of the parameters, in the order of the pattern and still
  /// percent-encoded.
  final List<String> values;

  /// The match of the pattern at [rank] with its parameter [values].
  const RouteMatch({required this.rank, required this.values});
}

/// What [call] gives, its refusal by the engine thrown as an
/// [ArgumentError] about [value].
T _refusing<T>({required Object value, required T Function() call}) {
  try {
    return call();
  } on KitFailure catch (failure) {
    throw ArgumentError.value(value, 'pattern', failure.message);
  }
}
