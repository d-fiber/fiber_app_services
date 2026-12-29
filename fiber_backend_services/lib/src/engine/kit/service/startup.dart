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
import 'package:fiber_backend_services/src/engine/kit/call/codec.dart';

/// The operations of `engine_kit::service::ops` this file calls.
abstract final class _Op {
  /// `STARTUP_NEW`.
  static const int create = 0x2310;

  /// `STARTUP_INITIALIZE`.
  static const int initialize = 0x2311;

  /// `STARTUP_MARK`.
  static const int mark = 0x2312;

  /// `STARTUP_FAILED`.
  static const int failed = 0x2313;

  /// `STARTUP_DISPOSE`.
  static const int dispose = 0x2314;

  /// `STARTUP_DISPOSED`.
  static const int disposed = 0x2315;
}

/// A step of a start or a disposal of a server.
enum StartupStep {
  /// Waits for the run given with the decision: in a start, for a disposal
  /// still running, whatever its outcome; in a disposal, for the start still
  /// running, and the disposal ends there when that start failed.
  wait,

  /// Initializes the capabilities.
  initializeCapabilities,

  /// Creates the services.
  create,

  /// Starts the work of the capabilities.
  start,

  /// Marks the services ready, through [ServerStartup.mark].
  ready,

  /// Marks the services no longer ready, through [ServerStartup.mark].
  unready,

  /// Releases the services.
  dispose,

  /// Disposes of the capabilities.
  disposeCapabilities,
}

/// What a call to start a server does, which [ServerStartup.decideInitialize]
/// decides.
sealed class StartupStart {
  /// A decision.
  const StartupStart();
}

/// Joins the start already running, numbered [run].
final class StartupJoin extends StartupStart {
  /// The start joined.
  final int run;

  /// The join of [run].
  const StartupJoin(this.run);
}

/// Starts as [run], after the disposal [after] when one is running, through
/// [steps].
final class StartupRun extends StartupStart {
  /// The number of this start.
  final int run;

  /// The disposal to wait for, when one is running.
  final int? after;

  /// What the start runs, in order.
  final List<StartupStep> steps;

  /// A start of its parts.
  const StartupRun({required this.run, required this.after, required this.steps});
}

/// What follows a failed start, which [ServerStartup.failed] decides.
final class StartupFailure {
  /// Whether it was still the start running, which is then forgotten.
  final bool isCurrent;

  /// What undoes it, each step run whatever the others give.
  final List<StartupStep> steps;

  /// A failure of its parts.
  const StartupFailure({required this.isCurrent, required this.steps});
}

/// What a call to dispose of a server does, which [ServerStartup.decideDispose]
/// decides.
sealed class StartupDispose {
  /// A decision.
  const StartupDispose();
}

/// Runs [steps] alone: the closing of the capabilities for a server whose
/// start never gave a release, or a release when nothing runs.
final class StartupDisposeAlone extends StartupDispose {
  /// What the disposal runs.
  final List<StartupStep> steps;

  /// The steps of the disposal.
  const StartupDisposeAlone(this.steps);
}

/// Joins the disposal already running, numbered [run].
final class StartupDisposeJoin extends StartupDispose {
  /// The disposal joined.
  final int run;

  /// The join of [run].
  const StartupDisposeJoin(this.run);
}

/// Closes as [run], after the start [after] when it is not ready yet,
/// through [steps].
final class StartupDisposeRun extends StartupDispose {
  /// The number of this disposal.
  final int run;

  /// The start to wait for, when it is not ready yet.
  final int? after;

  /// What the disposal runs, in order.
  final List<StartupStep> steps;

  /// A disposal of its parts.
  const StartupDisposeRun({required this.run, required this.after, required this.steps});
}

/// The start and the disposal of the services of a server, decided by the
/// engine as calls overlap: a start joins the one running or waits for a
/// disposal still running, a disposal waits for a start not ready yet, and a
/// failed start undoes itself.
///
/// The host keeps its futures and callbacks, numbers them by the run each
/// decision gives, and runs the steps in order.
///
/// ```dart
/// final startup = ServerStartup();
/// final start = startup.decideInitialize(isWithCapabilities: false) as StartupRun;
/// start.steps; // [StartupStep.create, StartupStep.ready]
/// ```
final class ServerStartup {
  /// The handle of the state in the engine.
  final int _handle;

  /// A server that has not started.
  factory ServerStartup() => ServerStartup._(kitCall(op: _Op.create, write: (_) {}).u64());

  ServerStartup._(this._handle) {
    kitHandles.attach(this, _handle);
  }

  /// Decides a call to start, with the capabilities when
  /// [isWithCapabilities].
  StartupStart decideInitialize({required bool isWithCapabilities}) {
    final answer = kitCall(
      op: _Op.initialize,
      write: (arguments) => arguments
        ..u64(_handle)
        ..u8(isWithCapabilities ? 1 : 0),
    );
    if (answer.u8() == 0) return StartupJoin(answer.u64());
    return StartupRun(run: answer.u64(), after: _optional(answer), steps: _steps(answer));
  }

  /// Records whether the services are ready, as [StartupStep.ready] or
  /// [StartupStep.unready] runs.
  void mark({required bool isReady}) => kitCall(
    op: _Op.mark,
    write: (arguments) => arguments
      ..u64(_handle)
      ..u8(isReady ? 1 : 0),
  );

  /// Decides what follows the failure of the start [run].
  StartupFailure failed(int run) {
    final answer = kitCall(
      op: _Op.failed,
      write: (arguments) => arguments
        ..u64(_handle)
        ..u64(run),
    );
    return StartupFailure(isCurrent: answer.boolean(), steps: _steps(answer));
  }

  /// Decides a call to dispose, [isServer] for the disposal of the
  /// server, which uses the release the last start gave.
  StartupDispose decideDispose({required bool isServer}) {
    final answer = kitCall(
      op: _Op.dispose,
      write: (arguments) => arguments
        ..u64(_handle)
        ..u8(isServer ? 1 : 0),
    );
    return switch (answer.u8()) {
      1 => StartupDisposeJoin(answer.u64()),
      3 => StartupDisposeRun(run: answer.u64(), after: _optional(answer), steps: _steps(answer)),
      _ => StartupDisposeAlone(_steps(answer)),
    };
  }

  /// Records that the disposal [run] ended, and answers whether it was
  /// still the disposal running.
  bool disposed(int run) => kitCall(
    op: _Op.disposed,
    write: (arguments) => arguments
      ..u64(_handle)
      ..u64(run),
  ).boolean();
}

/// The optional run [answer] holds next.
int? _optional(KitReader answer) => answer.boolean() ? answer.u64() : null;

/// The steps [answer] holds next.
List<StartupStep> _steps(KitReader answer) => List.unmodifiable(answer.bytes().map((code) => StartupStep.values[code]));
