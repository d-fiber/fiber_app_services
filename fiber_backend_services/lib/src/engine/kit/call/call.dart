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

import 'dart:convert';
import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'package:fiber_backend_services/src/engine/kit/call/codec.dart';

/// The failure of a call of the kit.
///
/// An outcome the caller expects, a value that does not decrypt or a token
/// that does not verify, comes back as a value; a failure is a setting the
/// kit refuses, which [kind] says is [KitFailureKind.setting] and whose
/// [message] says what was expected, or a bug of the binding.
///
/// ```dart
/// try {
///   ColumnCipher.parse('k1:AAAA');
/// } on KitFailure catch (failure) {
///   failure.message; // 'the key k1 of 32 bytes'
/// }
/// ```
final class KitFailure implements Exception {
  /// What kind of failure it is.
  final KitFailureKind kind;

  /// What went wrong; for a setting, what was expected, such as `the key k1
  /// of 32 bytes`.
  final String message;

  /// A failure of [kind] saying [message].
  const KitFailure({required this.kind, required this.message});

  @override
  String toString() => 'KitFailure (${kind.name}): $message';
}

/// The kinds of [KitFailure], numbered as `engine_kit::failure::Kind`.
enum KitFailureKind {
  /// The call itself is wrong: a bug of the binding.
  invalid,

  /// A setting is refused.
  setting,

  /// The kit failed for a reason of its own.
  internal,
}

/// Runs the operation [op] of the kit, its arguments written by [write],
/// and gives a reader on its answer.
///
/// The call is a leaf call that passes the arguments without a copy, since
/// the kit never calls back into Dart; an operation that takes long, like
/// hashing a password, goes through an isolate of its own.
///
/// Throws a [KitFailure] when the kit refuses the call.
///
/// ```dart
/// final reader = kitCall(op: 0x010D, write: (arguments) => arguments
///   ..text('secret')
///   ..text('access-token v1'));
/// reader.bytes().length; // 32
/// ```
KitReader kitCall({required int op, required void Function(KitWriter arguments) write}) {
  final arguments = KitWriter();
  write(arguments);
  final input = arguments.finish();
  final answer = _engineCall(op, input.address, input.length, _length);
  final size = _length.value;
  final framed = Uint8List.fromList(answer.asTypedList(size));
  _engineFree(answer, size);
  final status = framed.isEmpty ? KitFailureKind.internal.index + 1 : framed[0];
  if (status != 0) {
    throw KitFailure(
      kind: KitFailureKind.values[(status - 1).clamp(0, 2)],
      message: utf8.decode(Uint8List.sublistView(framed, 1), allowMalformed: true),
    );
  }
  return KitReader(Uint8List.sublistView(framed, 1));
}

/// Runs the operation [op] of the kit on [length] bytes at [data] and
/// gives the framed outcome, its length in [outLength], for [_engineFree].
///
/// It is declared here, beside its one caller, and not in `native.dart`:
/// a leaf call that passes `Uint8List.address` gets a trampoline in the
/// library that declares the function, and when a later compilation adds
/// such a call, as a second test file of one run does, the incremental
/// compiler does not emit that library again, so the call fails with a
/// `NoSuchMethodError` on the trampoline.
@Native<Pointer<Uint8> Function(Uint32, Pointer<Uint8>, IntPtr, Pointer<IntPtr>)>(
  symbol: 'engine_call',
  assetId: 'package:fiber_backend_services/src/engine/native.dart',
  isLeaf: true,
)
external Pointer<Uint8> _engineCall(
  int op,
  Pointer<Uint8> data,
  int length,
  Pointer<IntPtr> outLength,
);

/// Frees [length] bytes at [data] the kit handed over.
///
/// It is declared here rather than taken from `native.dart`, so that the
/// kit compiles without the server's functions: a test of the kit alone
/// would otherwise compile `native.dart` first, without the trampolines
/// of the server's leaf calls that pass `Uint8List.address`, and the
/// incremental compiler would reuse that library for the next test file
/// of the run, whose server calls then fail with a `NoSuchMethodError`.
@Native<Void Function(Pointer<Uint8>, IntPtr)>(
  symbol: 'engine_free',
  assetId: 'package:fiber_backend_services/src/engine/native.dart',
  isLeaf: true,
)
external void _engineFree(Pointer<Uint8> data, int length);

/// The place the kit writes the length of its answer, one per isolate and
/// kept for its life, so that a call allocates nothing native.
final Pointer<IntPtr> _length = malloc<IntPtr>();

/// The number of the operation that releases a handle.
const int _release = 0x0001;

/// Releases [handle], a value the kit keeps for this binding.
void kitRelease(int handle) {
  if (handle == 0) return;
  kitCall(op: _release, write: (arguments) => arguments.u64(handle)).boolean();
}

/// The finalizer that releases the handle of a value Dart no longer holds.
///
/// A handle is kept for the whole process, so an object of this binding
/// that holds one attaches itself here with its handle: once the object is
/// collected, the kit drops the value. Nothing waits for it, since the
/// value only holds memory.
final Finalizer<int> kitHandles = Finalizer(kitRelease);
