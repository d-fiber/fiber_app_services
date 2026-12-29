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
  /// `CONTENT_MATCHES`.
  static const int matches = 0x0901;

  /// `CONTENT_STRIP`.
  static const int strip = 0x0902;

  /// `CONTENT_BLUR_HASH`.
  static const int blurHash = 0x0903;

  /// `CONTENT_STREAM_OPEN`.
  static const int streamOpen = 0x0904;

  /// `CONTENT_STREAM_FEED`.
  static const int streamFeed = 0x0905;

  /// `CONTENT_STREAM_FINISH`.
  static const int streamFinish = 0x0906;
}

/// The number of first bytes the signature of a kind other than `text`
/// and `csv` reads, `engine_kit::capabilities::storage::content::SIGNATURE_LEN`.
const int _signatureLength = 12;

/// The kinds whose every byte the check reads, since every byte must be
/// UTF-8.
const Set<String> _readWhole = {'text', 'csv'};

/// Whether [bytes] start the way the kind of file [kind] does, the kind
/// named as scribe names it: `png`, `jpeg`, `heic`, `text`...
///
/// Only the first 12 bytes cross into the kit, except for `text` and
/// `csv`, whose every byte must be UTF-8 without a NUL byte, so checking a
/// part of 8 MiB copies 12 bytes. An MP4 is any ISO media file whose brand
/// no other kind claims, and `binary` matches anything.
///
/// Throws a [KitFailure] of kind invalid for a [kind] the kit does not
/// name.
///
/// ```dart
/// fileMatches(kind: 'png', bytes: Uint8List.fromList([0xFF, 0xD8, 0xFF])); // false
/// fileMatches(kind: 'jpeg', bytes: Uint8List.fromList([0xFF, 0xD8, 0xFF])); // true
/// ```
bool fileMatches({required String kind, required Uint8List bytes}) {
  final checked = _readWhole.contains(kind) || bytes.length <= _signatureLength
      ? bytes
      : Uint8List.sublistView(bytes, 0, _signatureLength);
  return kitCall(
    op: _Op.matches,
    write: (arguments) => arguments
      ..text(kind)
      ..bytes(checked),
  ).boolean();
}

/// What [stripFileMetadata] made of a file.
sealed class StrippedFile {}

/// A file whose structure carries no metadata the kit knows how to find,
/// or none at all, to keep as it came, without a copy.
final class UnchangedFile extends StrippedFile {}

/// A file without the metadata a camera or an editor wrote in it.
final class CleanedFile extends StrippedFile {
  /// The bytes of the file without its metadata, the same picture byte for
  /// byte.
  final Uint8List bytes;

  /// A file whose cleaned content is [bytes].
  CleanedFile(this.bytes);
}

/// A file whose structure cannot be read to its end where metadata may
/// hide, such as an HEIC whose items cannot be found for sure, to refuse
/// rather than keep with what it may hold.
final class RefusedFile extends StrippedFile {}

/// [bytes], a file declared of [kind], without the metadata a camera, a
/// phone, a recorder or an editor wrote in it: the GPS position, the date,
/// the device, the author, the tags.
///
/// The kit picks its cleaner by the first bytes of the file, not by
/// [kind]: images (JPEG, PNG, WebP, GIF, HEIC, AVIF, TIFF and raw photos),
/// videos (MP4, MOV, 3GP, WebM, MKV) and sound (MP3, FLAC, WAV, M4A). A
/// format that addresses its own bytes by offsets is cleaned in place,
/// each block keeping its length; the others are copied without their
/// blocks. A structure the kit does not know, and text, are
/// [UnchangedFile]. Nothing is decoded, so the output is a walk over the
/// blocks; for JPEG, PNG, WebP, HEIC and AVIF it is the one scribe wrote in
/// pure Dart, byte for byte.
///
/// The file is copied once into the call, and the cleaned file once out
/// of the kit; [CleanedFile.bytes] is a view of that copy. The call blocks
/// the calling isolate for about 0.35 ms per MiB, copies included.
///
/// Throws a [KitFailure] of kind invalid for a [kind] the kit does not
/// name.
///
/// ```dart
/// switch (stripFileMetadata('jpeg', photo)) {
///   case CleanedFile(:final bytes): store(bytes);
///   case UnchangedFile(): store(photo);
///   case RefusedFile(): refuse();
/// }
/// ```
StrippedFile stripFileMetadata(String kind, Uint8List bytes) {
  final reader = kitCall(
    op: _Op.strip,
    write: (arguments) => arguments
      ..text(kind)
      ..bytes(bytes),
  );
  return switch (reader.u8()) {
    0 => UnchangedFile(),
    1 => CleanedFile(reader.bytesInPlace()),
    _ => RefusedFile(),
  };
}

/// Whether [hash] is a well-formed blurhash, the preview a client sends
/// with an image.
///
/// Its first character gives the number of components, from 1 to 9 on
/// each axis, which fixes its length at `4 + 2 × x × y` characters, every
/// one from the base 83 alphabet.
///
/// ```dart
/// isValidBlurHash('LEHV6nWB2yk8pyo0adR*.7kCMdnj'); // true
/// ```
bool isValidBlurHash(String hash) => kitCall(op: _Op.blurHash, write: (arguments) => arguments.text(hash)).boolean();

/// Why a [MetadataStream] refused a file.
enum MetadataRefusal {
  /// The structure of the file, or a block that holds metadata, cannot be
  /// read to its end.
  unreadable,

  /// A block to hold, or a file that only cleans whole, is larger than the
  /// limit the stream was opened with.
  tooLarge,
}

/// What a call to a [MetadataStream] gave.
sealed class MetadataPart {}

/// The bytes of the cleaned file a call made ready, possibly none.
final class CleanedPart extends MetadataPart {
  /// The next bytes of the cleaned file, a view of the answer of the kit.
  final Uint8List bytes;

  /// The part [bytes].
  CleanedPart(this.bytes);
}

/// The refusal of the file, after which the stream refuses every call.
final class RefusedPart extends MetadataPart {
  /// Why the file was refused.
  final MetadataRefusal refusal;

  /// The refusal for [refusal].
  RefusedPart(this.refusal);
}

/// The removal of the metadata of a file that arrives in chunks, such as
/// a video sent to a bucket in parts, without holding it whole.
///
/// A file is a sequence of blocks, and its metadata sit in a few small
/// ones: the kit holds those until whole, cleans them, and passes every
/// other byte as it comes, so an upload of a gigabyte holds the `moov` box
/// of its video, some hundred kilobytes, and not its samples. A file that
/// only cleans whole, a TIFF, an HEIC or a WebP, is held whole within
/// the limit the stream is opened with. The bytes that come out are those [stripFileMetadata] gives for
/// the whole file, however it was cut.
///
/// The stream lives in the kit; [finish] and [close] release it, and so
/// does the collection of this object.
///
/// ```dart
/// final stream = MetadataStream(limit: 64 * 1024 * 1024);
/// try {
///   await for (final chunk in body) {
///     switch (stream.feed(chunk)) {
///       case CleanedPart(:final bytes): send(bytes);
///       case RefusedPart(): return refuse();
///     }
///   }
///   ...stream.finish()...
/// } finally {
///   stream.close();
/// }
/// ```
final class MetadataStream {
  /// The handle of the stream in the kit.
  final int _handle;

  /// Whether the stream was released.
  bool _isClosed = false;

  /// A stream that holds at most [limit] bytes at once.
  factory MetadataStream(int limit) => MetadataStream._(
    kitCall(op: _Op.streamOpen, write: (arguments) => arguments.u64(limit)).u64(),
  );

  /// A stream on the stream of [_handle] in the kit.
  MetadataStream._(this._handle) {
    kitHandles.attach(this, _handle);
  }

  /// The bytes of the cleaned file [chunk], the next bytes of the file,
  /// makes ready.
  ///
  /// Throws a [StateError] once the stream is closed.
  MetadataPart feed(List<int> chunk) {
    final bytes = chunk is Uint8List ? chunk : Uint8List.fromList(chunk);
    return _part(
      kitCall(
        op: _Op.streamFeed,
        write: (arguments) => arguments
          ..u64(_open)
          ..bytes(bytes),
      ),
    );
  }

  /// The last bytes of the cleaned file, once the file has ended; the
  /// stream is then released.
  ///
  /// Throws a [StateError] once the stream is closed.
  MetadataPart finish() {
    final part = _part(
      kitCall(op: _Op.streamFinish, write: (arguments) => arguments.u64(_open)),
    );
    close();
    return part;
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
    if (_isClosed) throw StateError('The metadata stream is closed.');
    return _handle;
  }

  /// The part [reader] answers.
  static MetadataPart _part(KitReader reader) => switch (reader.u8()) {
    0 => CleanedPart(reader.bytesInPlace()),
    2 => RefusedPart(MetadataRefusal.tooLarge),
    _ => RefusedPart(MetadataRefusal.unreadable),
  };
}
