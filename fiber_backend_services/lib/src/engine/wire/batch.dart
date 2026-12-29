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

/// The size of the head of an event: a `u8` kind, a `u64` number, a `u32`
/// length.
const _eventHead = 13;

/// Hands each event of [batch], the bytes `Bridge::take` gives, to
/// [handle], in order: its kind, the number of its request, and its bytes,
/// a view into the batch.
///
/// The engine wakes a worker once for all the events that arrive before it
/// takes them, so a burst of requests costs one wake of the isolate rather
/// than one per request.
///
/// Throws a [FormatException] for an event cut short, once every whole
/// event before it was handled, rather than drop the rest of the batch in
/// silence.
///
/// ```dart
/// forEachEvent(batch: batch, handle: (kind, id, bytes) => print('$kind for $id'));
/// ```
void forEachEvent({
  required Uint8List batch,
  required void Function(int kind, int id, Uint8List bytes) handle,
}) {
  final view = ByteData.sublistView(batch);
  var at = 0;
  while (at < batch.length) {
    if (at + _eventHead > batch.length) {
      throw const FormatException('an event cut short');
    }
    final kind = batch[at];
    final id = view.getUint64(at + 1, Endian.little);
    final length = view.getUint32(at + 9, Endian.little);
    final start = at + _eventHead;
    at = start + length;
    if (at > batch.length) throw const FormatException('an event cut short');
    handle(kind, id, Uint8List.sublistView(batch, start, at));
  }
}
