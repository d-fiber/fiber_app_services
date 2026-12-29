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
  /// `FORM_ENCODING`.
  static const int encoding = 0x0E01;

  /// `FORM_URLENCODED`.
  static const int urlEncoded = 0x0E02;

  /// `FORM_FEED`.
  static const int feed = 0x0E03;

  /// `FORM_FINISH`.
  static const int finish = 0x0E04;
}

/// How a body sent with a content type writes its form, as
/// [formEncoding] reads it.
sealed class FormEncoding {
  /// An encoding.
  const FormEncoding();
}

/// A body that is not a form.
final class NotAForm extends FormEncoding {
  /// The MIME type its content type names, lowercased, such as
  /// `application/json`; empty when the body has no content type.
  final String mimeType;

  /// A body whose content type names [mimeType].
  const NotAForm(this.mimeType);
}

/// A form sent as `application/x-www-form-urlencoded`, read whole by
/// [readUrlEncoded].
final class UrlEncodedForm extends FormEncoding {
  /// The encoding.
  const UrlEncodedForm();
}

/// A form sent as `multipart/form-data`, read by its [parser] as its bytes
/// arrive.
final class MultipartForm extends FormEncoding {
  /// The parser of this body, opened on its boundary.
  final MultipartParser parser;

  /// The form read by [parser].
  const MultipartForm(this.parser);
}

/// A `multipart/form-data` content type without a boundary it can be read
/// by.
final class MultipartWithoutBoundary extends FormEncoding {
  /// The encoding.
  const MultipartWithoutBoundary();
}

/// How a body sent with [contentType] writes its form, read by the kit.
///
/// The MIME type is what comes before the first space, tab or `;`,
/// lowercased; a multipart one needs a `boundary` parameter, read by the
/// grammar of a media type, its value a token or a quoted string.
///
/// ```dart
/// switch (formEncoding(request.headers['content-type'])) {
///   case MultipartForm(:final parser):
///     // feed it the body
///   case UrlEncodedForm():
///     // readUrlEncoded(await request.body())
///   case NotAForm(:final mimeType):
///     throw StateError('not a form: $mimeType');
///   case MultipartWithoutBoundary():
///     throw const FormatException('no boundary');
/// }
/// ```
FormEncoding formEncoding(String? contentType) {
  final reader = kitCall(
    op: _Op.encoding,
    write: (arguments) => arguments.optionalText(contentType),
  );
  return switch (reader.u8()) {
    0 => NotAForm(reader.text()),
    1 => const UrlEncodedForm(),
    2 => MultipartForm(MultipartParser._(reader.u64())),
    _ => const MultipartWithoutBoundary(),
  };
}

/// What [readUrlEncoded] read.
sealed class UrlEncodedFields {
  /// An outcome.
  const UrlEncodedFields();
}

/// The fields of a URL-encoded form.
final class ReadUrlEncoded extends UrlEncodedFields {
  /// The fields by name, in the order each name first came; a name sent
  /// twice keeps its last value.
  final Map<String, String> fields;

  /// The form of [fields].
  const ReadUrlEncoded(this.fields);
}

/// A URL-encoded body that does not read.
final class RefusedUrlEncoded extends UrlEncodedFields {
  /// Why it does not read.
  final UrlEncodedRefusal reason;

  /// The body refused for [reason].
  const RefusedUrlEncoded(this.reason);
}

/// Why a URL-encoded body does not read, in the order the kit numbers
/// them.
enum UrlEncodedRefusal {
  /// A name or a value holds a character beyond ASCII.
  illegalEncoding,

  /// A `%` without two characters after it.
  truncated,

  /// A `%` followed by a character that is not a hexadecimal digit.
  invalidHex,

  /// The decoded bytes are not UTF-8.
  notUtf8,

  /// The form holds more than 1000 names, the most a form holds in every
  /// language.
  tooManyFields,
}

/// The fields of [body], a form sent as
/// `application/x-www-form-urlencoded`, read by the kit.
///
/// The body is split at each `&` and each piece at its first `=`; `+`
/// reads as a space and `%` with two hexadecimal digits as that byte, the
/// bytes then read as UTF-8. A piece without `=` is a name with an empty
/// value, a piece that starts with `=` is skipped.
///
/// ```dart
/// readUrlEncoded('name=ink+jar&count=2');
/// // ReadUrlEncoded({name: ink jar, count: 2})
/// ```
UrlEncodedFields readUrlEncoded(String body) {
  final reader = kitCall(op: _Op.urlEncoded, write: (arguments) => arguments.text(body));
  final outcome = reader.u8();
  if (outcome != 0) return RefusedUrlEncoded(UrlEncodedRefusal.values[outcome - 1]);
  final count = reader.u32();
  return ReadUrlEncoded({
    for (var index = 0; index < count; index++) reader.text(): reader.text(),
  });
}

/// A reader of one `multipart/form-data` body, fed chunk by chunk, which
/// [formEncoding] opens.
///
/// Each chunk is answered with the [FormEvent]s it completes: a text field
/// once its value is whole, a file as its start, its bytes and its end.
/// The kit holds no more than the head of the current part, the value of
/// a text field and a few bytes that could start a delimiter; each part is
/// bound there, its head to 16 KiB and a text field to 1 MiB, and a form to
/// 1000 parts, the same bounds in every language. The bytes of a file come
/// back as views of the chunk that carried them, so a chunk must not be
/// changed once fed.
///
/// The parser lives in the kit; [finish] and [close] release it, and so
/// does the collection of this object.
///
/// ```dart
/// final parser = (formEncoding(contentType) as MultipartForm).parser;
/// try {
///   await for (final chunk in body) {
///     handle(parser.feed(chunk));
///   }
///   handle(parser.finish());
/// } finally {
///   parser.close();
/// }
/// ```
final class MultipartParser {
  /// The handle of the parser in the kit.
  final int _handle;

  /// Whether the parser was released.
  bool _isClosed = false;

  /// A parser on the parser of [_handle] in the kit.
  MultipartParser._(this._handle) {
    kitHandles.attach(this, _handle);
  }

  /// The events [chunk], the next bytes of the body, completes.
  ///
  /// A [FormRefused] is the last event of a body: the parser reads nothing
  /// after it, nor after the closing boundary.
  ///
  /// Throws a [StateError] once the parser is closed.
  List<FormEvent> feed(List<int> chunk) {
    final bytes = chunk is Uint8List ? chunk : Uint8List.fromList(chunk);
    return _events(
      chunk: bytes,
      reader: kitCall(
        op: _Op.feed,
        write: (arguments) => arguments
          ..u64(_open)
          ..bytes(bytes),
      ),
    );
  }

  /// The events the end of the body completes, a [FormRefused] unless the
  /// body ended with its closing boundary or was refused already; the
  /// parser is then released.
  ///
  /// Throws a [StateError] once the parser is closed.
  List<FormEvent> finish() {
    final events = _events(
      chunk: Uint8List(0),
      reader: kitCall(op: _Op.finish, write: (arguments) => arguments.u64(_open)),
    );
    close();
    return events;
  }

  /// Releases the parser in the kit; later calls do nothing.
  void close() {
    if (_isClosed) return;
    _isClosed = true;
    kitRelease(_handle);
  }

  /// The handle of a parser still open.
  ///
  /// Throws a [StateError] once it is closed.
  int get _open {
    if (_isClosed) throw StateError('The multipart parser is closed.');
    return _handle;
  }

  /// The events [reader] holds, whose ranges are views of [chunk].
  static List<FormEvent> _events({required Uint8List chunk, required KitReader reader}) => [
    for (var count = reader.u32(); count > 0; count--)
      switch (reader.u8()) {
        0 => FormField(name: reader.text(), value: reader.text()),
        1 => FormFileStart(name: reader.text(), fileName: reader.text(), contentType: reader.optionalText()),
        2 => FormFileBytes(reader.bytes()),
        3 => FormFileBytes(
          Uint8List.sublistView(chunk, reader.u32(), reader.u32()),
        ),
        4 => const FormFileEnd(),
        5 => FormRefused(kind: FormRefusal.malformed, detail: reader.text()),
        6 => FormRefused(kind: FormRefusal.nameless, detail: reader.text()),
        _ => FormRefused(kind: FormRefusal.overBound, detail: reader.text()),
      },
  ];
}

/// What a chunk of a multipart body completes, in the order the body
/// carries it.
sealed class FormEvent {
  /// An event.
  const FormEvent();
}

/// A text field, its value whole.
final class FormField extends FormEvent {
  /// The name of the field.
  final String name;

  /// Its value, read as UTF-8.
  final String value;

  /// The field [name] holding [value].
  const FormField({required this.name, required this.value});
}

/// The start of a file; its bytes follow, then [FormFileEnd].
final class FormFileStart extends FormEvent {
  /// The name of the field that carries the file.
  final String name;

  /// The name the client gave the file, as sent; it is not a safe path.
  final String fileName;

  /// The `Content-Type` header of the part, as sent, or null without one.
  final String? contentType;

  /// The file [fileName] of the field [name], of [contentType].
  const FormFileStart({required this.name, required this.fileName, required this.contentType});
}

/// Bytes of the current file.
final class FormFileBytes extends FormEvent {
  /// The bytes, often a view of the chunk that carried them.
  final Uint8List bytes;

  /// The [bytes] of the file.
  const FormFileBytes(this.bytes);
}

/// The end of the current file.
final class FormFileEnd extends FormEvent {
  /// The event.
  const FormFileEnd();
}

/// The refusal of the body; nothing more is read.
final class FormRefused extends FormEvent {
  /// Why the body is refused.
  final FormRefusal kind;

  /// For [FormRefusal.malformed], where the body leaves the format; for
  /// [FormRefusal.nameless], the `Content-Disposition` of the part; for
  /// [FormRefusal.overBound], which bound, such as `a field over 1048576
  /// bytes`.
  final String detail;

  /// The refusal of [kind], with its [detail].
  const FormRefused({required this.kind, required this.detail});
}

/// Why a multipart body is refused.
enum FormRefusal {
  /// It does not follow the format.
  malformed,

  /// A `form-data` part has no name.
  nameless,

  /// A part, or the form, is over a bound of the kit.
  overBound,
}
