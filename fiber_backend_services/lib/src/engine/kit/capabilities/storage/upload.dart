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

import 'dart:typed_data';

import 'package:fiber_backend_services/src/engine/kit/call/call.dart';
import 'package:fiber_backend_services/src/engine/kit/call/codec.dart';

/// The operations of `engine_kit::op` this file calls.
abstract final class _Op {
  /// `UPLOAD_LIMITS`.
  static const int limits = 0x1A01;

  /// `UPLOAD_START`.
  static const int start = 0x1A02;

  /// `UPLOAD_CHUNK`.
  static const int chunk = 0x1A03;

  /// `UPLOAD_SESSION`.
  static const int session = 0x1A04;

  /// `UPLOAD_STREAM_OPEN`.
  static const int streamOpen = 0x1A06;

  /// `UPLOAD_STREAM_FEED`.
  static const int streamFeed = 0x1A07;

  /// `UPLOAD_STREAM_FINISH`.
  static const int streamFinish = 0x1A08;

  /// `UPLOAD_TOKEN`.
  static const int token = 0x1A09;
}

/// The bounds of an upload sent in parts, read once from the kit.
final _UploadLimits _limits = () {
  final answer = kitCall(op: _Op.limits, write: (_) {});
  return _UploadLimits(chunkBytes: answer.u64(), maxFileBytes: answer.u64());
}();

/// The bounds of an upload sent in parts.
final class _UploadLimits {
  /// The size of every part but the last.
  final int chunkBytes;

  /// The largest file an upload takes.
  final int maxFileBytes;

  const _UploadLimits({required this.chunkBytes, required this.maxFileBytes});
}

/// The size of every part of an upload but the last, 8 MiB.
int get uploadChunkBytes => _limits.chunkBytes;

/// The largest file an upload takes, 80 GiB: the 10 000 parts of S3.
int get uploadMaxFileBytes => _limits.maxFileBytes;

/// Why the server turns down the start or a part of an upload, in words
/// the client may show.
final class UploadRefusal {
  /// The kind, as scribe names its refusals: `invalid`, `tooLarge` or
  /// `conflict`.
  final String kind;

  /// What went wrong, in English.
  final String message;

  /// The field of the request it is about, `name`, `size`, `offset` or
  /// `length`, or null.
  final String? field;

  /// A refusal of [kind] saying [message], about [field] when given.
  const UploadRefusal({required this.kind, required this.message, this.field});

  /// The refusal [answer] holds, after its tag.
  factory UploadRefusal._read(KitReader answer) {
    final kind = answer.text();
    final message = answer.text();
    return UploadRefusal(kind: kind, message: message, field: answer.optionalText());
  }
}

/// The refusal of the start of an upload of [size] bytes named [name],
/// under a route that takes at most [maxFileBytes], or null when it may
/// start.
///
/// A name holds 1 to 255 characters, none a control character, a slash or
/// a backslash, and is neither `.` nor `..`; an empty file is refused.
///
/// ```dart
/// uploadStartRefusal(name: 'clip.mp4', size: 10, maxFileBytes: 100); // null
/// uploadStartRefusal(name: 'clip.mp4', size: 101, maxFileBytes: 100)?.kind; // tooLarge
/// ```
UploadRefusal? uploadStartRefusal({
  required String name,
  required int size,
  required int maxFileBytes,
}) {
  final answer = kitCall(
    op: _Op.start,
    write: (arguments) => arguments
      ..text(name)
      ..u64(size)
      ..u64(maxFileBytes),
  );
  return answer.u8() == 0 ? null : UploadRefusal._read(answer);
}

/// What the server does with a part of an upload.
sealed class UploadChunk {
  /// A decision of the kit.
  const UploadChunk();
}

/// The part is the next one, stored as part [part] from 1.
final class UploadAppend extends UploadChunk {
  /// The number of the part in the store, from 1.
  final int part;

  /// Whether the part ends the file.
  final bool isLast;

  /// The part numbered [part], ending the file when [isLast].
  const UploadAppend({required this.part, required this.isLast});
}

/// The server holds the part already, sent again after its answer was
/// lost.
final class UploadHeld extends UploadChunk {
  /// Whether the part ends the file, which finishes the upload again.
  final bool isLast;

  /// A part held already, ending the file when [isLast].
  const UploadHeld(this.isLast);
}

/// The part is not one the upload takes.
final class UploadRefused extends UploadChunk {
  /// Why.
  final UploadRefusal refusal;

  /// A part refused for [refusal].
  const UploadRefused(this.refusal);
}

/// What the server does with a part of [length] bytes starting at
/// [offset], in an upload of [size] bytes of which it holds [received].
///
/// Every part starts on a multiple of [uploadChunkBytes] and holds that
/// many bytes, but the last. A part that starts where the server stopped
/// is appended, one that ends before is held already, and one after a gap
/// is a `conflict`.
///
/// ```dart
/// planUploadChunk(size: 10, received: 0, offset: 0, length: 10); // UploadAppend(part: 1, last: true)
/// ```
UploadChunk planUploadChunk({
  required int size,
  required int received,
  required int offset,
  required int length,
}) {
  final answer = kitCall(
    op: _Op.chunk,
    write: (arguments) => arguments
      ..u64(size)
      ..u64(received)
      ..u64(offset)
      ..u64(length),
  );
  return switch (answer.u8()) {
    0 => UploadAppend(part: answer.u32(), isLast: answer.boolean()),
    1 => UploadHeld(answer.boolean()),
    _ => UploadRefused(UploadRefusal._read(answer)),
  };
}

/// Where an upload lives: the hash of its token and the key its parts go
/// to.
///
/// ```dart
/// final session = uploadSessionOf(token);
/// session?.stagingKey; // uploads/staging/9f2c...
/// ```
final class UploadSession {
  /// The SHA-256 of the token, which the database keeps.
  final String id;

  /// The key the parts of the upload go to.
  final String stagingKey;

  /// The session of [id] whose parts go to [stagingKey].
  const UploadSession({required this.id, required this.stagingKey});
}

/// The session [token] names, or null for a text that is not a token, 43
/// characters of base64url.
///
/// The database keeps its `id`, the SHA-256 of the token, never
/// the token itself, so a copy of the database lets nobody resume an
/// upload.
///
/// ```dart
/// uploadSessionOf('short'); // null
/// ```
UploadSession? uploadSessionOf(String token) {
  final answer = kitCall(op: _Op.session, write: (arguments) => arguments.text(token));
  if (!answer.boolean()) return null;
  return UploadSession(id: answer.text(), stagingKey: answer.text());
}

/// A new upload in parts: the token its client sends with every part, and
/// the session the token names.
///
/// ```dart
/// final upload = newUploadSession();
/// upload.token.length; // 43
/// uploadSessionOf(upload.token)?.id == upload.id; // true
/// ```
final class NewUploadSession {
  /// The bearer of the upload, 32 random bytes in unpadded base64url, which
  /// only its client holds.
  final String token;

  /// The SHA-256 of the token in hexadecimal, the key of its row.
  final String id;

  /// The key of the object its parts go to, under `.uploads/`.
  final String stagingKey;

  /// The upload of [token], whose row is keyed by [id] and whose parts wait
  /// at [stagingKey].
  const NewUploadSession({required this.token, required this.id, required this.stagingKey});
}

/// Opens a new upload in parts, its token drawn from the random bytes of
/// the system by the kit.
///
/// ```dart
/// final upload = newUploadSession();
/// ```
NewUploadSession newUploadSession() {
  final answer = kitCall(op: _Op.token, write: (_) {});
  final token = answer.text();
  return NewUploadSession(token: token, id: answer.text(), stagingKey: answer.text());
}

/// Why the kit turns a streamed file down.
enum UploadRejection {
  /// More bytes arrived than the bucket takes, or the removal of the
  /// metadata had to hold more than that at once.
  tooLarge,

  /// The bytes that arrived are more or fewer than the sender announced.
  notAsAnnounced,

  /// The metadata of the file cannot be read, so cannot be removed.
  metadataUnreadable,

  /// The first part does not carry the signature of the type.
  notOfType,
}

/// What a chunk fed to an [UploadStream] gives.
sealed class UploadStreamStep {
  /// A step of a stream.
  const UploadStreamStep();
}

/// The parts to send now, in order; the first opens the upload in parts.
final class UploadStreamParts extends UploadStreamStep {
  /// The parts, each of [uploadChunkBytes].
  final List<Uint8List> parts;

  /// The parts [parts].
  const UploadStreamParts(this.parts);
}

/// How the stream of an [UploadStream] ended.
sealed class UploadStreamEnding {
  /// An ending of a stream.
  const UploadStreamEnding();
}

/// The file is turned down for [rejection]; the parts sent are abandoned.
final class UploadStreamRejected implements UploadStreamStep, UploadStreamEnding {
  /// Why the file is turned down.
  final UploadRejection rejection;

  /// A file turned down for [rejection].
  const UploadStreamRejected(this.rejection);
}

/// A file that ended: the parts to send first, its SHA-256 and its size as
/// stored.
sealed class UploadStreamWritten extends UploadStreamEnding {
  /// The parts to send before anything else, in order.
  final List<Uint8List> sent;

  /// The SHA-256 of the file as stored, in lower-case hexadecimal.
  final String checksum;

  /// The size of the file as stored, its metadata removed.
  final int stored;

  /// A file whose [sent] parts go first, of [checksum] and [stored] bytes.
  const UploadStreamWritten({required this.sent, required this.checksum, required this.stored});
}

/// A file no larger than one part, written in one call once [isOfType].
final class UploadStreamWhole extends UploadStreamWritten {
  /// The whole file.
  final Uint8List bytes;

  /// Whether the file carries the signature of its type; the file is
  /// turned down otherwise.
  final bool isOfType;

  /// The file [bytes], which carries the signature of its type when
  /// [isOfType].
  const UploadStreamWhole({
    required this.bytes,
    required super.sent,
    required this.isOfType,
    required super.checksum,
    required super.stored,
  });
}

/// A file written in parts: [then], when there is one, then [complete],
/// which completes the upload.
final class UploadStreamInParts extends UploadStreamWritten {
  /// The part to send before the last, or null.
  final Uint8List? then;

  /// The part that completes the upload.
  final Uint8List complete;

  /// The parts [then] and [complete], after [sent].
  const UploadStreamInParts({
    required this.complete,
    required super.sent,
    required this.then,
    required super.checksum,
    required super.stored,
  });
}

/// A file streamed to a bucket, fed chunk by chunk: the kit counts its
/// bytes against the largest size and the size announced, removes its
/// metadata as they pass, hashes it, and cuts it into parts of
/// [uploadChunkBytes], the last full part held back until more bytes
/// arrive, so that the last part completes the upload and a file no larger
/// than one part is written in one call.
///
/// The stream lives in the kit; [close] releases it, and so does the
/// collection of this object.
///
/// ```dart
/// final stream = UploadStream(kind: 'mp4', largest: 1 << 30, length: null, isClean: true);
/// try {
///   await for (final chunk in body) {
///     switch (stream.feed(chunk)) {
///       case UploadStreamParts(:final parts):
///         for (final part in parts) await upload.send(part);
///       case UploadStreamRejected(:final rejection):
///         return rejection;
///     }
///   }
///   final ending = stream.finish();
/// } finally {
///   stream.close();
/// }
/// ```
final class UploadStream {
  /// The handle of the stream in the kit.
  final int _handle;

  /// Whether the stream was released.
  bool _isClosed = false;

  /// A stream of a file of the kind [kind], as `fileMatches` names it, of
  /// at most [largest] bytes, announced as [length] bytes unless null, its
  /// metadata removed when [isClean].
  factory UploadStream({
    required String kind,
    required int largest,
    required int? length,
    required bool isClean,
  }) => UploadStream._(
    kitCall(
      op: _Op.streamOpen,
      write: (arguments) {
        arguments
          ..text(kind)
          ..u64(largest)
          ..u8(length == null ? 0 : 1);
        if (length != null) arguments.i64(length);
        arguments.u8(isClean ? 1 : 0);
      },
    ).u64(),
  );

  /// A stream on the handle [_handle] of the kit.
  UploadStream._(this._handle) {
    kitHandles.attach(this, _handle);
  }

  /// Takes [chunk], the next bytes that arrived, and answers the parts to
  /// send or why the file is turned down.
  ///
  /// Throws a [StateError] once the stream is closed.
  UploadStreamStep feed(List<int> chunk) {
    final answer = kitCall(
      op: _Op.streamFeed,
      write: (arguments) => arguments
        ..u64(_open)
        ..bytes(chunk),
    );
    return switch (answer.u8()) {
      0 => UploadStreamParts(_parts(answer)),
      _ => UploadStreamRejected(UploadRejection.values[answer.u8()]),
    };
  }

  /// Ends the stream and answers how the file is written, or why it is
  /// turned down.
  ///
  /// Throws a [StateError] once the stream is closed.
  UploadStreamEnding finish() {
    final answer = kitCall(op: _Op.streamFinish, write: (arguments) => arguments.u64(_open));
    final end = answer.u8();
    if (end == 2) return UploadStreamRejected(UploadRejection.values[answer.u8()]);
    final sent = _parts(answer);
    final checksum = answer.text();
    final stored = answer.u64();
    if (end == 0) {
      return UploadStreamWhole(
        sent: sent,
        bytes: answer.bytesInPlace(),
        isOfType: answer.boolean(),
        checksum: checksum,
        stored: stored,
      );
    }
    final then = _parts(answer);
    return UploadStreamInParts(
      sent: sent,
      complete: answer.bytesInPlace(),
      then: then.isEmpty ? null : then.first,
      checksum: checksum,
      stored: stored,
    );
  }

  /// Releases the stream in the kit; later calls do nothing.
  void close() {
    if (_isClosed) return;
    _isClosed = true;
    kitRelease(_handle);
  }

  /// The handle of a stream still open.
  ///
  /// Throws a [StateError] once it is closed.
  int get _open {
    if (_isClosed) throw StateError('The upload stream is closed.');
    return _handle;
  }

  /// The parts that come next in [answer], views of it.
  static List<Uint8List> _parts(KitReader answer) => [
    for (var left = answer.u32(); left > 0; left--) answer.bytesInPlace(),
  ];
}
