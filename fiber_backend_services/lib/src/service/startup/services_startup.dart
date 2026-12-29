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

import 'package:fiber_backend_services/src/engine/kit.dart'
    show
        ServerStartup,
        StartupDisposeAlone,
        StartupDisposeJoin,
        StartupDisposeRun,
        StartupJoin,
        StartupRun,
        StartupStep;
import 'package:fiber_backend_services/src/service/scope/lifecycle_callbacks.dart';
import 'package:fiber_backend_services/src/service/startup/capabilities/capabilities_startup.dart';
import 'package:fiber_backend_services/src/service/startup/capabilities/project_capabilities.dart';
import 'package:fiber_observable/fiber_observable.dart';

/// What the generated `Services.initialize()` and `Services.dispose()` run:
/// the setup of the capabilities, the start of the services, and their
/// release.
///
/// The start is one place so that what a project needs before its first
/// service, and releases after its last one, starts here, around the
/// services, without a change to the code `scribe generate` writes: the
/// capabilities the environment configures are initialized before the
/// first service is created, their work starts once the last one is, and
/// they are disposed of after the services are released.
///
/// The engine decides each call as calls overlap (`ServerStartup`): what
/// a start or a disposal runs, which future it joins and which it waits for.
/// This class keeps the futures and the callbacks, and runs the steps.
abstract final class ServicesStartup {
  /// The decisions of the engine.
  static final ServerStartup _startup = ServerStartup();

  /// The last start, by its run.
  static _Run? _started;

  /// The last disposal, by its run.
  static _Run? _disposed;

  /// Releases the services [initialize] started, for [disposeCurrent].
  static DisposeServices? _disposeServices;

  /// What [isInitialized] shows.
  static final ObservableBoolean _isInitialized = ObservableBoolean();

  /// Whether [initialize] completed and [dispose] was not called since, now and
  /// as it changes; a failed [initialize] leaves it `false`.
  static final Observable<bool> isInitialized = _isInitialized.observable();

  /// Initializes the capabilities [capabilities] declares, then runs
  /// [createServices], which creates the services of the generated
  /// `Services`, then starts the work of the capabilities.
  ///
  /// The capabilities are initialized from `Environment.current`, for a
  /// process of [isolates] isolates. Without [capabilities], none is: a test that
  /// only reads fakes, or services that need no capability, need no
  /// variable.
  ///
  /// Calling it again while it runs or once it ran gives the future of the
  /// first call. Called while a [dispose] runs, it starts once that [dispose]
  /// completed. When it throws, what it started is released with
  /// [disposeServices], the capabilities disposed of, and a later call tries
  /// again.
  static Future<void> initialize({
    required CreateServices createServices,
    required DisposeServices disposeServices,
    ProjectCapabilities? capabilities,
    int isolates = 1,
  }) {
    switch (_startup.decideInitialize(isWithCapabilities: capabilities != null)) {
      case StartupJoin(:final run):
        return _future(last: _started, run: run);
      case StartupRun(:final run, :final after, :final steps):
        _disposeServices = disposeServices;
        late final Future<void> started;
        started =
            _start(
              steps: steps,
              after: after == null ? null : _future(last: _disposed, run: after),
              createServices: createServices,
              capabilities: capabilities,
              isolates: isolates,
            ).catchError((Object error, StackTrace stackTrace) async {
              final failure = _startup.failed(run);
              if (failure.isCurrent && identical(_started?.future, started)) _started = null;
              for (final step in failure.steps) {
                try {
                  await _undo(step: step, disposeServices: disposeServices);
                } on Object {
                  // The error of the start explains more than one of its undoing.
                }
              }
              Error.throwWithStackTrace(error, stackTrace);
            });
        _started = _Run(run: run, future: started);
        return started;
    }
  }

  /// Releases the services the last [initialize] started and disposes of
  /// the capabilities, as [dispose] does, without the generated `Services`: the
  /// server of this package (`server.dart`) calls it once it stopped serving.
  ///
  /// It only disposes of the capabilities when [initialize] never ran.
  static Future<void> disposeCurrent() => _disposeAs(isServer: true, disposeServices: _disposeServices);

  /// Releases the services with [disposeServices], which also releases the
  /// fakes a test registered, then disposes of the capabilities.
  ///
  /// Before [initialize], it releases only those fakes. Calling it again
  /// while it runs gives the future of the first call. It waits for an
  /// [initialize] still running, and does nothing more when that one failed,
  /// since it released what it started itself.
  static Future<void> dispose(DisposeServices disposeServices) =>
      _disposeAs(isServer: false, disposeServices: disposeServices);

  /// Disposes as the engine decides, [isServer] for [disposeCurrent].
  static Future<void> _disposeAs({required bool isServer, required DisposeServices? disposeServices}) {
    switch (_startup.decideDispose(isServer: isServer)) {
      case StartupDisposeJoin(:final run):
        return _future(last: _disposed, run: run);
      case StartupDisposeAlone(:final steps):
        return _undo(step: steps.single, disposeServices: disposeServices);
      case StartupDisposeRun(:final run, :final after, :final steps):
        late final Future<void> disposal;
        disposal =
            _disposeSteps(
              steps: steps,
              after: after == null ? null : _future(last: _started, run: after),
              disposeServices: disposeServices!,
            ).whenComplete(() {
              if (_startup.disposed(run) && identical(_disposed?.future, disposal)) _disposed = null;
            });
        _disposed = _Run(run: run, future: disposal);
        return disposal;
    }
  }

  /// Runs the [steps] of a start, after [after] when a disposal runs.
  static Future<void> _start({
    required List<StartupStep> steps,
    required Future<void>? after,
    required CreateServices createServices,
    required ProjectCapabilities? capabilities,
    required int isolates,
  }) async {
    for (final step in steps) {
      switch (step) {
        case StartupStep.wait:
          await after?.then<void>((_) {}, onError: (Object _) {});
        case StartupStep.initializeCapabilities:
          await CapabilitiesStartup.initialize(capabilities!, isolates: isolates);
        case StartupStep.create:
          await createServices();
        case StartupStep.start:
          CapabilitiesStartup.start();
        case StartupStep.ready:
          _mark(true);
        case StartupStep.unready || StartupStep.dispose || StartupStep.disposeCapabilities:
          throw StateError('$step is not a step of a start');
      }
    }
  }

  /// Runs the [steps] of a disposal, after [after] when the start is not
  /// ready yet; the capabilities are disposed of even when the release
  /// throws.
  static Future<void> _disposeSteps({
    required List<StartupStep> steps,
    required Future<void>? after,
    required DisposeServices disposeServices,
  }) async {
    Object? failure;
    StackTrace? failureTrace;
    for (final step in steps) {
      switch (step) {
        case StartupStep.wait:
          try {
            await after;
          } on Object {
            return;
          }
        case StartupStep.unready:
          _mark(false);
        case StartupStep.dispose:
          try {
            await disposeServices();
          } on Object catch (error, stackTrace) {
            failure = error;
            failureTrace = stackTrace;
          }
        case StartupStep.disposeCapabilities:
          await CapabilitiesStartup.dispose();
        case StartupStep.initializeCapabilities || StartupStep.create || StartupStep.start || StartupStep.ready:
          throw StateError('$step is not a step of a disposal');
      }
    }
    if (failure != null) Error.throwWithStackTrace(failure, failureTrace!);
  }

  /// Runs [step], the release of the services or the disposal of the
  /// capabilities.
  static Future<void> _undo({required StartupStep step, required DisposeServices? disposeServices}) => switch (step) {
    StartupStep.dispose => disposeServices!(),
    StartupStep.disposeCapabilities => CapabilitiesStartup.dispose(),
    _ => throw StateError('$step does not undo a start'),
  };

  /// Records whether the services are ready, in the engine and in
  /// [isInitialized].
  static void _mark(bool isReady) {
    _startup.mark(isReady: isReady);
    if (isReady) {
      _isInitialized.set(true);
    } else {
      _isInitialized.set(false);
    }
  }

  /// The future of [run], which [last] holds.
  static Future<void> _future({required _Run? last, required int run}) {
    if (last == null || last.run != run) throw StateError('no future is kept for the run $run');
    return last.future;
  }
}

/// A start or a disposal, by the run the engine gave it.
final class _Run {
  /// The number of the run.
  final int run;

  /// What the run completes with.
  final Future<void> future;

  /// The [future] of [run].
  const _Run({required this.run, required this.future});
}
