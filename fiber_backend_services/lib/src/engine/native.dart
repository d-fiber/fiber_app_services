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

/// The C functions of the engine, as `dart:ffi` calls them.
///
/// Each function is the one of the same name in the crate `engine-ffi`,
/// found in the library the build hook compiles and bundles under this
/// library's address. The calls on the path of a request are leaf calls:
/// they return at once, never call back into Dart and never wait for a
/// thread that does, so a `Uint8List` passes by its address, without a
/// copy. Starting, attaching, detaching and stopping may wait, and are
/// ordinary calls, during which the VM can reach a safepoint.
///
/// The engine wakes an isolate by posting an integer to a native port of
/// it, never by calling a function of it: a port outlives its isolate
/// safely, the post just fails, where a `NativeCallable` is freed with its
/// isolate and calling it then would crash the process. So an isolate that
/// ends without closing what it opened costs nothing but its own work.
@DefaultAsset('package:fiber_backend_services/src/engine/native.dart')
library;

import 'dart:async';
import 'dart:ffi';
import 'dart:isolate';

/// A port the engine wakes by posting to it, its posts handed to [onPost]
/// in the zone this is called in, named [name] for the tools of the VM.
///
/// It is what a `NativeCallable.listener` holds inside, without the native
/// function around it that dies with the isolate.
RawReceivePort engineReceivePort({required void Function(Object? kind) onPost, required String name}) =>
    RawReceivePort(Zone.current.bindUnaryCallbackGuarded(onPost), name);

/// The native port the engine posts the wakes of [port] to, once it knows
/// how to post: the engine is told once per isolate, on its first port.
int enginePort(RawReceivePort port) {
  if (!_isPosting) throw StateError('the engine cannot post to a native port');
  return port.sendPort.nativePort;
}

/// Whether the engine was given `Dart_PostCObject`, set on first read in
/// each isolate; every isolate hands over the same function, and the engine
/// keeps the first.
final bool _isPosting = _enginePortsInitialize(NativeApi.postCObject.cast()) == 1;

/// Hands the engine [post], the function it posts to native ports with.
@Native<Uint8 Function(Pointer<Void>)>(symbol: 'engine_ports_initialize')
external int _enginePortsInitialize(Pointer<Void> post);

/// The version of the layout of the bytes that cross the boundary.
@Native<Uint32 Function()>(symbol: 'engine_abi_version', isLeaf: true)
external int engineAbiVersion();

/// Frees [length] bytes at [data] the engine handed over.
@Native<Void Function(Pointer<Uint8>, IntPtr)>(
  symbol: 'engine_free',
  isLeaf: true,
)
external void engineFree(Pointer<Uint8> data, int length);

/// Starts a server from [length] bytes of JSON at [config], waking the
/// native port [logger] for its lines, unless it is 0, or gives a null
/// pointer with the reason in [error].
@Native<
  Pointer<Void> Function(
    Pointer<Uint8>,
    IntPtr,
    Int64,
    Pointer<Pointer<Uint8>>,
    Pointer<IntPtr>,
  )
>(symbol: 'engine_server_start')
external Pointer<Void> engineServerStart(
  Pointer<Uint8> config,
  int length,
  int logger,
  Pointer<Pointer<Uint8>> error,
  Pointer<IntPtr> errorLength,
);

/// The port [server] listens on.
@Native<Uint16 Function(Pointer<Void>)>(
  symbol: 'engine_server_port',
  isLeaf: true,
)
external int engineServerPort(Pointer<Void> server);

/// Adds a worker to [server] woken for its requests through the native
/// port [port], and gives its number.
@Native<Int64 Function(Pointer<Void>, Int64)>(
  symbol: 'engine_worker_attach',
)
external int engineWorkerAttach(Pointer<Void> server, int port);

/// Takes every event waiting for the worker numbered [worker], 0 for the
/// logger, its length in [length]; null when none waits.
@Native<Pointer<Uint8> Function(Pointer<Void>, Int64, Pointer<IntPtr>)>(
  symbol: 'engine_worker_take',
  isLeaf: true,
)
external Pointer<Uint8> engineWorkerTake(
  Pointer<Void> server,
  int worker,
  Pointer<IntPtr> length,
);

/// Removes the worker numbered [worker] from [server].
@Native<Void Function(Pointer<Void>, Int64)>(
  symbol: 'engine_worker_detach',
)
external void engineWorkerDetach(Pointer<Void> server, int worker);

/// Stops [server] within [graceMs], then posts to the native port [done].
@Native<Void Function(Pointer<Void>, Uint64, Int64)>(symbol: 'engine_server_shutdown')
external void engineServerShutdown(Pointer<Void> server, int graceMs, int done);

/// Frees [server] once it stopped.
@Native<Void Function(Pointer<Void>)>(
  symbol: 'engine_server_free',
)
external void engineServerFree(Pointer<Void> server);

/// What [server] counted, in the text format of Prometheus.
@Native<Pointer<Uint8> Function(Pointer<Void>, Pointer<IntPtr>)>(
  symbol: 'engine_server_metrics',
  isLeaf: true,
)
external Pointer<Uint8> engineServerMetrics(
  Pointer<Void> server,
  Pointer<IntPtr> length,
);

/// Answers the request [id] with [status], [headers] and a body of
/// [bodyKind].
@Native<
  Int32 Function(
    Pointer<Void>,
    Uint64,
    Uint16,
    Pointer<Uint8>,
    IntPtr,
    Pointer<Uint8>,
    IntPtr,
    Uint8,
  )
>(symbol: 'engine_respond', isLeaf: true)
external int engineRespond(
  Pointer<Void> server,
  int id,
  int status,
  Pointer<Uint8> headers,
  int headersLength,
  Pointer<Uint8> body,
  int bodyLength,
  int bodyKind,
);

/// Writes [length] bytes at [data] to the streamed response of [id].
@Native<Int32 Function(Pointer<Void>, Uint64, Pointer<Uint8>, IntPtr)>(
  symbol: 'engine_write',
  isLeaf: true,
)
external int engineWrite(
  Pointer<Void> server,
  int id,
  Pointer<Uint8> data,
  int length,
);

/// Ends the streamed response of [id], or breaks it when [abort] is 1.
@Native<Int32 Function(Pointer<Void>, Uint64, Uint8)>(
  symbol: 'engine_end',
  isLeaf: true,
)
external int engineEnd(Pointer<Void> server, int id, int abort);

/// Bounds what is left of the body of [id] to [maxBytes] and to
/// [timeoutUs] microseconds from now: 0 when the route's bound stands, 1
/// when [maxBytes] is now the bound, 2 when the body is already past it,
/// -1 when it cannot be bounded.
@Native<Int32 Function(Pointer<Void>, Uint64, Uint64, Uint64)>(
  symbol: 'engine_bound_body',
  isLeaf: true,
)
external int engineBoundBody(Pointer<Void> server, int id, int maxBytes, int timeoutUs);

/// Reads the next chunk of the body of [id].
@Native<Int32 Function(Pointer<Void>, Uint64)>(
  symbol: 'engine_read_body',
  isLeaf: true,
)
external int engineReadBody(Pointer<Void> server, int id);

/// Accepts the socket the request [id] opens, within its ping interval in
/// milliseconds, its largest message and the most bytes queued for the
/// client, each zero for the bound of its route.
@Native<
  Int32 Function(
    Pointer<Void>,
    Uint64,
    Pointer<Uint8>,
    IntPtr,
    Pointer<Uint8>,
    IntPtr,
    Uint64,
    Uint64,
    Uint64,
  )
>(symbol: 'engine_accept_socket', isLeaf: true)
external int engineAcceptSocket(
  Pointer<Void> server,
  int id,
  Pointer<Uint8> protocol,
  int protocolLength,
  Pointer<Uint8> headers,
  int headersLength,
  int pingIntervalMs,
  int maxMessageBytes,
  int maxQueuedBytes,
);

/// Sends a message of [kind] on the socket of [id].
@Native<Int32 Function(Pointer<Void>, Uint64, Uint8, Pointer<Uint8>, IntPtr)>(
  symbol: 'engine_socket_send',
  isLeaf: true,
)
external int engineSocketSend(
  Pointer<Void> server,
  int id,
  int kind,
  Pointer<Uint8> data,
  int length,
);

/// Closes the socket of [id] with [code] and a reason.
@Native<Int32 Function(Pointer<Void>, Uint64, Uint16, Pointer<Uint8>, IntPtr)>(
  symbol: 'engine_socket_close',
  isLeaf: true,
)
external int engineSocketClose(
  Pointer<Void> server,
  int id,
  int code,
  Pointer<Uint8> reason,
  int length,
);
