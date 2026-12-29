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

/// The operations of `engine_kit::service::ops` this file calls.
abstract final class _Op {
  /// `SCOPE_NEW`.
  static const int create = 0x2320;

  /// `SCOPE_INITIALIZE`.
  static const int initialize = 0x2321;

  /// `SCOPE_SETTLE`.
  static const int settle = 0x2322;

  /// `SCOPE_DONE`.
  static const int done = 0x2323;

  /// `SCOPE_DISPOSE`.
  static const int dispose = 0x2324;

  /// `SCOPE_CREATED`.
  static const int created = 0x2325;

  /// `SCOPE_RELEASE`.
  static const int release = 0x2326;
}

/// What a call to start the services of a registry does, which
/// [ScopeLifecycle.decideInitialize] decides.
sealed class ScopeStart {
  /// A decision.
  const ScopeStart();
}

/// Joins the start already running, numbered [run].
final class ScopeJoin extends ScopeStart {
  /// The start joined.
  final int run;

  /// The join of [run].
  const ScopeJoin(this.run);
}

/// Refuses: a slot holds a service already.
final class ScopeRefused extends ScopeStart {
  /// The refusal.
  const ScopeRefused();
}

/// Starts as [run].
final class ScopeRun extends ScopeStart {
  /// The number of this start.
  final int run;

  /// The start [run].
  const ScopeRun(this.run);
}

/// What follows a start of a registry that settled.
enum ScopeSettled {
  /// The services are ready.
  ready,

  /// The services it created are released, whatever the release gives.
  release,
}

/// The starts and the releases of the services of one registry, decided
/// by the engine: a second start joins the first, a start refuses while a
/// slot is filled, and a release waits for a start still running, then
/// releases the services the last created first.
///
/// The host numbers its slots as it declares them, and keeps the services.
///
/// ```dart
/// final scope = ScopeLifecycle();
/// scope.decideInitialize(isFilled: false); // ScopeRun(1)
/// scope
///   ..created(2)
///   ..created(0);
/// scope.release(); // [0, 2]
/// ```
final class ScopeLifecycle {
  /// The handle of the state in the engine.
  final int _handle;

  /// A registry with nothing started.
  factory ScopeLifecycle() => ScopeLifecycle._(kitCall(op: _Op.create, write: (_) {}).u64());

  ScopeLifecycle._(this._handle) {
    kitHandles.attach(this, _handle);
  }

  /// What follows a start that settled, failed when [isFailed].
  static ScopeSettled settle({required bool isFailed}) =>
      ScopeSettled.values[kitCall(op: _Op.settle, write: (arguments) => arguments.u8(isFailed ? 1 : 0)).u8()];

  /// Decides a call to start, [isFilled] when a slot holds a service
  /// already.
  ScopeStart decideInitialize({required bool isFilled}) {
    final answer = kitCall(
      op: _Op.initialize,
      write: (arguments) => arguments
        ..u64(_handle)
        ..u8(isFilled ? 1 : 0),
    );
    return switch (answer.u8()) {
      0 => ScopeJoin(answer.u64()),
      1 => const ScopeRefused(),
      _ => ScopeRun(answer.u64()),
    };
  }

  /// Records that the start [run] is over, the release of a failed one
  /// included.
  void done(int run) => kitCall(
    op: _Op.done,
    write: (arguments) => arguments
      ..u64(_handle)
      ..u64(run),
  );

  /// The start a release waits for first, when one is running.
  int? dispose() {
    final answer = kitCall(op: _Op.dispose, write: (arguments) => arguments.u64(_handle));
    return answer.boolean() ? answer.u64() : null;
  }

  /// Records that the slot [slot] was filled.
  void created(int slot) => kitCall(
    op: _Op.created,
    write: (arguments) => arguments
      ..u64(_handle)
      ..u32(slot),
  );

  /// The slots to release, the last filled first, then forgotten.
  List<int> release() {
    final answer = kitCall(op: _Op.release, write: (arguments) => arguments.u64(_handle));
    return List.unmodifiable([for (var count = answer.u32(); count > 0; count--) answer.u32()]);
  }
}
