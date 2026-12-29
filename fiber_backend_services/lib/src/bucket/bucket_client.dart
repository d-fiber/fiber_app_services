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

import 'package:fiber_backend_services/src/bucket/bucket_capability.dart';
import 'package:fiber_backend_services/src/bucket/content/file_metadata.dart';
import 'package:fiber_backend_services/src/bucket/content/file_type.dart';
import 'package:fiber_backend_services/src/bucket/declaration/key_template.dart';
import 'package:fiber_backend_services/src/bucket/index/object_index.dart';
import 'package:fiber_backend_services/src/bucket/index/stored_object.dart';
import 'package:fiber_backend_services/src/bucket/object_store.dart';
import 'package:fiber_backend_services/src/bucket/object_writes.dart';
import 'package:fiber_backend_services/src/bucket/streamed_upload.dart';
import 'package:fiber_backend_services/src/bucket/upload_refusals.dart';
import 'package:fiber_backend_services/src/bucket/upload_result.dart';
import 'package:fiber_backend_services/src/bucket/visibility.dart';
import 'package:fiber_backend_services/src/clients/cloud/signing/payload_hash.dart';
import 'package:fiber_backend_services/src/database/table/write/write_result.dart';
import 'package:fiber_backend_services/src/support/declaration_seal.dart';
import 'package:fiber_backend_services/src/types/errors/programming_error.dart';
import 'package:fiber_backend_services/src/types/pagination/page.dart';
import 'package:fiber_backend_services/src/types/pagination/page_request.dart';
import 'package:fiber_backend_services/src/types/values/size.dart';

/// One kind of file the project stores: where each one goes, what it may
/// be, how large, and who reads it.
///
/// A file sent by a client is checked before it is kept, its type by its
/// signature and its size against a bound, and indexed in Postgres, so
/// that a copy of the buckets and a dump of the index move a project with
/// its files. A declaration says all of it once: the template of the key,
/// with a `{parameter}` for each part a route fills, whether the files
/// are public or private, and the types and the size it accepts.
///
/// It checks what its declaration announced, the type, the size and the
/// arguments, and nothing about who calls: the route decides whether the
/// caller may touch a file, and passes the arguments it trusts. The
/// arguments fill the parameters of the template in order.
///
/// A project declares it in its `scribe.xml`: the generator of
/// `scribe_cli` writes `Bucket.avatars` in
/// `lib/gen/capabilities/bucket.dart`, a [BucketClientBuilder] given its
/// settings by cascade and typed as this class. No two declarations start with
/// the same first segment, so that no key of one can be the key of another.
///
/// ```dart
/// final avatars = BucketClientBuilder('avatars')
///   ..public('avatars/{userId}')
///   ..accept(const [FileType.png, FileType.jpeg], maxSize: Size.megabytes(5));
///
/// final result = await Bucket.avatars.upload(bytes, [userId], filename: 'me.png');
/// final link = Bucket.avatars.url([userId]);
/// ```
final class BucketClient {
  /// The name of the declaration, such as `avatars`.
  final String name;

  /// The template of [BucketClientBuilder.public] or
  /// [BucketClientBuilder.private], or null until one is given.
  KeyTemplate? _template;

  /// How the files are read, given by [BucketClientBuilder.public] or
  /// [BucketClientBuilder.private].
  Visibility? _visibility;

  /// The types of [BucketClientBuilder.accept], or null until it is given.
  List<FileType>? _types;

  /// The bound of [BucketClientBuilder.accept], or null until it is given.
  Size? _maxSize;

  /// Whether [BucketClientBuilder.keepMetadata] was given.
  bool _isMetadataKept = false;

  /// The guard that refuses a setting given twice, or once this
  /// declaration served a call.
  late final DeclarationSeal _seal = DeclarationSeal(
    kind: 'bucket',
    name: name,
    sealed: 'is in use',
  );

  /// The kind of file named [name], which only [BucketClientBuilder.new]
  /// builds, and which the messages of its errors name.
  BucketClient._(this.name);

  /// Where each file goes, from the root of the bucket.
  ///
  /// Throws a [StateError] before [BucketClientBuilder.public] or
  /// [BucketClientBuilder.private].
  KeyTemplate get template => _template ?? (throw _noTemplate);

  /// How each file is read.
  ///
  /// Throws a [StateError] before [BucketClientBuilder.public] or
  /// [BucketClientBuilder.private].
  Visibility get visibility => _visibility ?? (throw _noTemplate);

  /// The types a file may be.
  ///
  /// Throws a [StateError] before [BucketClientBuilder.accept].
  List<FileType> get types => _types ?? (throw _noTypes);

  /// The largest a file may be.
  ///
  /// Throws a [StateError] before [BucketClientBuilder.accept].
  Size get maxSize => _maxSize ?? (throw _noTypes);

  /// Whether an uploaded image keeps the metadata it came with, false
  /// unless the declaration calls [BucketClientBuilder.keepMetadata].
  bool get isMetadataKept => _isMetadataKept;

  /// Writes [bytes], named [filename] by the sender, at the key [arguments]
  /// give.
  ///
  /// The type comes from the extension of [filename], and the bytes must
  /// carry its signature. An image may carry the [blurHash] its sender
  /// computed. Nothing is written when the answer is [TooLarge] or
  /// [UploadRejected].
  ///
  /// A JPEG, PNG, WebP, HEIC or AVIF image is kept without its metadata,
  /// the place and the date of the photo among them, unless the
  /// declaration calls [BucketClientBuilder.keepMetadata]: the object, its
  /// size and its checksum are those of the cleaned bytes
  /// ([withoutMetadata]). An HEIC or AVIF image whose metadata cannot be
  /// found for sure is refused.
  ///
  /// The bytes are written first, then the index. When the index refuses,
  /// the call throws and the bytes stay: they may have replaced a valid
  /// object, and the next upload brings both back in step. An upload that
  /// changes the visibility of a key removes the object from its former
  /// bucket, where it would otherwise stay readable.
  ///
  /// Throws an [ArgumentError] for [arguments] the template refuses, and a
  /// [StateError] when the index refuses the row.
  ///
  /// ```dart
  /// switch (await Bucket.avatars.upload(bytes, [userId], filename: 'me.png')) {
  ///   case Stored(:final object): return Ok(value: object);
  ///   case TooLarge() || UploadRejected(): ...
  /// }
  /// ```
  Future<UploadResult> upload(
    Uint8List bytes,
    List<String> arguments, {
    required String filename,
    String? blurHash,
  }) async {
    final path = _keyOf(arguments);
    if (bytes.length > maxSize.bytes) return TooLarge(maxSize);
    final type = FileType.forName(filename, types);
    if (type == null) return UploadRefusals.notAccepted;
    if (UploadRefusals.ofPreview(type: type, blurHash: blurHash) case final refusal?) return refusal;
    if (!type.matches(bytes)) return UploadRefusals.notOfType(type);
    final kept = _isMetadataKept ? bytes : await withoutMetadata(type, bytes);
    if (kept == null) return UploadRefusals.metadataUnreadable;
    final previous = await findObject(path);
    final checksum = await sha256Hex(kept);
    await writeObject(path: path, bytes: kept, checksum: checksum, type: type, visibility: visibility);
    return indexObjectWritten(
      path: path,
      previous: previous,
      type: type,
      size: kept.length,
      checksum: checksum,
      blurHash: blurHash,
      visibility: visibility,
    );
  }

  /// Writes the file that [body] streams, named [filename] by the sender,
  /// at the key [arguments] give, as [upload] does, without holding it
  /// whole in memory.
  ///
  /// A route that reads a video of a gigabyte through [upload] holds a
  /// gigabyte per request. Here the bytes go to the bucket in parts of
  /// [uploadPartBytes] as they arrive, through the multipart upload of S3
  /// or the resumable upload of Cloud Storage, and an upload holds two parts,
  /// 16 MiB, beside the chunks of its body. The checks are those of
  /// [upload]: the size against [maxSize], counted as the bytes arrive,
  /// the type by the signature of the first part, the preview. [length],
  /// the size the sender announced, such as the `Content-Length` of the
  /// request, refuses a file too large before a byte is read, and a body
  /// that ends shorter or longer than it is refused. The SHA-256 of the
  /// index is computed as the bytes arrive.
  ///
  /// A file no larger than one part is written in one call. The metadata of
  /// the file are removed as it streams, unless this declaration keeps them
  /// (`keepMetadata`): the kit holds only the blocks that hold metadata,
  /// such as the `moov` box of a video, until they are whole and clean, and
  /// passes the samples as they come, so a video of a gigabyte holds some
  /// hundred kilobytes; a structure that only cleans whole, a TIFF, an HEIC
  /// or a WebP, is held whole within [maxSize]. The checksum and the size of
  /// the index are those of the cleaned file, and [maxSize] and [length]
  /// count the bytes that arrived. Text, whose every byte must be UTF-8, is
  /// read whole, then written as [upload] writes it; a store that cannot
  /// write in parts, such as one a project wrote, reads every file whole the
  /// same way.
  ///
  /// A refusal, or a failure of the stream or of the bucket, abandons the
  /// parts already sent, which the provider would otherwise keep, so that
  /// nothing is written at the key and what was there stays.
  ///
  /// Throws what [upload] throws, and what [body] throws.
  ///
  /// ```dart
  /// final result = await Bucket.videos.uploadStream(
  ///   body: request.read(),
  ///   arguments: [userId, videoId],
  ///   filename: 'holiday.mp4',
  ///   length: request.contentLength,
  /// );
  /// ```
  Future<UploadResult> uploadStream({
    required Stream<List<int>> body,
    required List<String> arguments,
    required String filename,
    int? length,
    String? blurHash,
  }) async {
    final path = _keyOf(arguments);
    if (length != null && length > maxSize.bytes) return TooLarge(maxSize);
    final type = FileType.forName(filename, types);
    if (type == null) return UploadRefusals.notAccepted;
    if (UploadRefusals.ofPreview(type: type, blurHash: blurHash) case final refusal?) return refusal;
    final store = BucketCapability.store;
    final isReadWhole = type == FileType.text || type == FileType.csv;
    if (store is! CheckedObjectStore || isReadWhole) {
      final bytes = await _readWhole(body);
      return switch (bytes) {
        null => TooLarge(maxSize),
        _ when length != null && bytes.length != length => UploadRefusals.notAsAnnounced,
        _ => upload(bytes, arguments, filename: filename, blurHash: blurHash),
      };
    }
    return StreamedUpload(
      store: store,
      path: path,
      type: type,
      visibility: visibility,
      maxSize: maxSize,
      length: length,
      isCleaned: !_isMetadataKept && carriesMetadata(type),
    ).run(body: body, blurHash: blurHash);
  }

  /// The object at the key [arguments] give, which [BucketKey.get] reads
  /// from the index.
  BucketKey key(List<String> arguments) => BucketKey._(bucket: this, arguments: arguments);

  /// The files stored below the first [arguments] of the template, which
  /// [BucketKeys.delete] removes.
  BucketKeys keys(List<String> arguments) => BucketKeys._(bucket: this, arguments: arguments);

  /// The object at the key [arguments] give, as [BucketKey.get] says.
  Future<StoredObject?> _find(List<String> arguments) async {
    final object = await findObject(_keyOf(arguments));
    return object == null ? null : BucketCapability.addressed(object);
  }

  /// The bytes at the key [arguments] give, read from the bucket of its
  /// visibility, or null.
  ///
  /// A cloud store reads at most [maxSize]: an object larger than this
  /// declaration accepts was not written through it, and throws a
  /// `CloudRefusal` before it fills the memory of the process.
  Future<Uint8List?> read(List<String> arguments) {
    final path = _keyOf(arguments);
    return switch (BucketCapability.store) {
      final CheckedObjectStore store => store.key(path, visibility: visibility).get(maxBytes: maxSize.bytes),
      final store => store.key(path, visibility: visibility).get(),
    };
  }

  /// The public address of the file at the key [arguments] give, without a
  /// version.
  ///
  /// Throws a [StateError] for a private declaration, read through
  /// [signedUrl].
  Uri url(List<String> arguments) {
    if (visibility != Visibility.public) {
      throw StateError(
        '${template.source} is private: hand out a signedUrl instead',
      );
    }
    return BucketCapability.publicUrl(_keyOf(arguments));
  }

  /// An address that reads the private file at the key [arguments] give
  /// until [validity] has passed, seven days at most.
  ///
  /// Throws a [StateError] for a public declaration, read through [url].
  Future<Uri> signedUrl(List<String> arguments, Duration validity) {
    if (visibility != Visibility.private) {
      throw StateError(
        '${template.source} is public: its url needs no signature',
      );
    }
    return BucketCapability.store.signedUrl(key: _keyOf(arguments), validity: validity);
  }

  /// Removes the file at the key [arguments] give, the bytes first and the
  /// index row after.
  ///
  /// Throws a [StateError] when the index refuses to forget the row.
  Future<void> remove(List<String> arguments) async {
    final path = _keyOf(arguments);
    final object = await findObject(path);
    await BucketCapability.store.keys([
      path,
    ], visibility: object?.visibility ?? visibility).delete();
    if (await forgetObjects([path]) case Rejected(:final refusal)) {
      throw StateError('The index refused to forget $path: ${refusal.message}');
    }
  }

  /// The files stored below the first [arguments] of the template, in key
  /// order.
  ///
  /// [arguments] fill the first parameters only, fewer than the template
  /// takes: for `contracts/{userId}/{documentId}`, `['42']` lists every
  /// contract of `42`. The index answers, not the bucket, and the prefix
  /// ends with a slash, so `user_1/` lists neither `userX1/` nor `user_12/`.
  ///
  /// Throws an [ArgumentError] for as many arguments as the template takes,
  /// or more.
  Future<Page<StoredObject>> list({required List<String> arguments, required PageRequest request}) async {
    final page = await objectsUnder(prefix: _prefixOf(arguments), request: request);
    return page.map(BucketCapability.addressed);
  }

  /// Removes the files below [arguments], as [BucketKeys.delete] says.
  Future<int> _removeBelow(List<String> arguments) async {
    final prefix = _prefixOf(arguments);
    var removed = 0;
    while (true) {
      final batch = await firstObjectsUnder(prefix: prefix, count: 500);
      if (batch.isEmpty) return removed;
      for (final visibility in Visibility.values) {
        final keys = [
          for (final o in batch)
            if (o.visibility == visibility) o.key,
        ];
        if (keys.isNotEmpty) {
          await BucketCapability.store.keys(keys, visibility: visibility).delete();
        }
      }
      switch (await forgetObjects(batch.map((o) => o.key).toList())) {
        case Written():
          removed += batch.length;
        case Rejected(:final refusal):
          throw StateError('The index refused a removal: ${refusal.message}');
      }
    }
  }

  /// The key [arguments] give, which seals this declaration.
  ObjectKey _keyOf(List<String> arguments) {
    _seal.seal();
    return template.render(arguments);
  }

  /// The prefix the first [arguments] give, which seals this declaration.
  String _prefixOf(List<String> arguments) {
    _seal.seal();
    return template.prefix(arguments);
  }

  /// The bytes [body] streams, or null once they pass [maxSize], when the
  /// stream is left unread.
  Future<Uint8List?> _readWhole(Stream<List<int>> body) async {
    final buffer = BytesBuilder();
    await for (final chunk in body) {
      if (chunk.length > maxSize.bytes - buffer.length) return null;
      buffer.add(chunk);
    }
    return buffer.takeBytes();
  }

  /// The error of a declaration read without its template.
  StateError get _noTemplate => StateError(
    'The bucket $name has no template: give it one with ..public(...) or '
    '..private(...).',
  );

  /// The error of a declaration read without the types it accepts.
  StateError get _noTypes => StateError(
    'The bucket $name accepts no type: give them with ..accept(...).',
  );
}

/// The rules of one kind of stored file, which its declaration writes by
/// cascade before the first upload: where each file goes and who reads it,
/// with [public] or [private], and what it may be, with [accept], all
/// required.
///
/// Where a file goes and what it may be belong to its declaration, written
/// once where the kind of file is named, not to the route that uploads one:
/// a route that widened the accepted types would let in files every other
/// route trusts to be checked. The generated member gives this builder its
/// settings and is typed as the [BucketClient] it is, so it uploads, reads
/// and removes files and offers none of the settings.
///
/// The generated code builds it with the name only. Each setting is given
/// once, and refused once the declaration served a call.
///
/// ```dart
/// final contracts = BucketClientBuilder('contracts')
///   ..private('contracts/{userId}/{documentId}')
///   ..accept(const [FileType.pdf], maxSize: Size.megabytes(20));
/// ```
final class BucketClientBuilder extends BucketClient {
  /// The rules of the kind of file named [name], which the generated code
  /// passes, and which the messages of its errors name.
  BucketClientBuilder(super.name) : super._();

  /// Stores each file at [template], read without a token by anyone who
  /// has its address.
  ///
  /// ```dart
  /// f..public('avatars/{userId}');
  /// ```
  ///
  /// Throws an [ArgumentError] when [template] is malformed or starts like
  /// another declaration, a [DuplicateDeclarationError] when this
  /// declaration has a template already, and a [StateError] once it served
  /// a call.
  void public(String template) => _place(template: template, visibility: Visibility.public);

  /// Stores each file at [template], read only through the signed addresses
  /// of [signedUrl].
  ///
  /// ```dart
  /// f..private('contracts/{userId}/{documentId}');
  /// ```
  ///
  /// Throws as [public] does.
  void private(String template) => _place(template: template, visibility: Visibility.private);

  /// Accepts files of [types] only, each at most [maxSize].
  ///
  /// The type of a file comes from the extension of its name, and its bytes
  /// must carry the signature of that type.
  ///
  /// ```dart
  /// f..accept(const [FileType.pdf], maxSize: Size.megabytes(20));
  /// ```
  ///
  /// Throws an [ArgumentError] when [types] is empty, a
  /// [DuplicateDeclarationError] when this declaration accepts types
  /// already, and a [StateError] once it served a call.
  void accept(List<FileType> types, {required Size maxSize}) {
    _seal.check(setting: 'accepted types', current: _types);
    if (types.isEmpty) throw ArgumentError.value(types, 'types', 'is empty');
    _types = List.unmodifiable(types);
    _maxSize = maxSize;
  }

  /// Keeps the metadata of every uploaded image as it came, where the
  /// declaration would otherwise strip it.
  ///
  /// The metadata of a photo says where and when it was taken and on which
  /// device: only a declaration whose files are read by their owner alone,
  /// and that needs them whole, such as the originals of a photo archive,
  /// keeps it.
  ///
  /// ```dart
  /// f..keepMetadata();
  /// ```
  ///
  /// Throws a [DuplicateDeclarationError] when given twice, and a
  /// [StateError] once this declaration served a call.
  void keepMetadata() {
    _seal.check(setting: 'metadata', current: _isMetadataKept ? true : null);
    _isMetadataKept = true;
  }

  /// Takes [template] and [visibility], once [template] is parsed and its
  /// first segment claimed among the declarations.
  void _place({required String template, required Visibility visibility}) {
    _seal.check(setting: 'template', current: _template);
    final parsed = KeyTemplate.parse(source: template);
    BucketCapability.claim(head: parsed.segments.first, template: template);
    _template = parsed;
    _visibility = visibility;
  }
}

/// The file of a [BucketClient] at one key, as [BucketClient.key] selects
/// it.
final class BucketKey {
  /// The declaration of the file.
  final BucketClient _bucket;

  /// The arguments of the template of the key.
  final List<String> _arguments;

  /// The file at the key `arguments` give in [_bucket].
  const BucketKey._({required this._bucket, required this._arguments});

  /// The object, as the index knows it, or null when nothing was uploaded
  /// there.
  ///
  /// ```dart
  /// final avatar = await Bucket.avatars.key([accountId]).get();
  /// ```
  Future<StoredObject?> get() => _bucket._find(_arguments);
}

/// The files of a [BucketClient] below the first arguments of its template,
/// as [BucketClient.keys] selects them.
final class BucketKeys {
  /// The declaration of the files.
  final BucketClient _bucket;

  /// The first arguments of the template.
  final List<String> _arguments;

  /// The files below `arguments` in [_bucket].
  const BucketKeys._({required this._bucket, required this._arguments});

  /// Removes every file stored below the arguments, as `list` reads them, and answers how many were removed.
  ///
  /// The bytes go first and the index rows after, so that a failure in
  /// between leaves a row pointing at nothing, which the next removal
  /// clears, rather than a public object still readable once forgotten.
  /// Objects go five hundred at a time. Throws a [StateError] when the
  /// index refuses a removal.
  ///
  /// ```dart
  /// final removed = await Bucket.contracts.keys([accountId]).delete();
  /// ```
  Future<int> delete() => _bucket._removeBelow(_arguments);
}
