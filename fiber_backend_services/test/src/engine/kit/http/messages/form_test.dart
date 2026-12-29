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
import 'dart:typed_data';

import 'package:fiber_backend_services/src/engine/kit.dart';
import 'package:test/test.dart';

List<int> wire(String text) => utf8.encode(text.replaceAll('\n', '\r\n'));

const String fieldAndFile =
    '--XyZ\n'
    'Content-Disposition: form-data; name="title"\n'
    '\n'
    'A pen\n'
    '--XyZ\n'
    'Content-Disposition: form-data; name="photo"; filename="pen.png"\n'
    'Content-Type: image/png\n'
    '\n'
    'PNG\n'
    '--XyZ--\n';

String read({required String contentType, required List<int> body, required int size}) {
  final parser = (formEncoding(contentType) as MultipartForm).parser;
  final out = <String>[];
  final file = BytesBuilder();
  void take(List<FormEvent> events) {
    for (final event in events) {
      switch (event) {
        case FormField(:final name, :final value):
          out.add('field $name=$value');
        case FormFileStart(:final name, :final fileName, :final contentType):
          out.add('file $name $fileName $contentType');
        case FormFileBytes(:final bytes):
          file.add(bytes);
        case FormFileEnd():
          out.add('bytes ${utf8.decode(file.takeBytes())}');
        case FormRefused(:final kind, :final detail):
          out.add('refused ${kind.name} $detail');
      }
    }
  }

  for (var at = 0; at < body.length; at += size) {
    final end = at + size < body.length ? at + size : body.length;
    take(parser.feed(body.sublist(at, end)));
  }
  take(parser.finish());
  return out.join('; ');
}

void main() {
  test('tells a form apart by its content type as scribe did in Dart', () {
    expect(
      (formEncoding('TEXT/Plain; charset=utf-8') as NotAForm).mimeType,
      'text/plain',
    );
    expect((formEncoding(null) as NotAForm).mimeType, '');
    expect((formEncoding('text') as NotAForm).mimeType, 'text/');
    expect(
      formEncoding('application/x-www-form-urlencoded;charset=x'),
      isA<UrlEncodedForm>(),
    );
    expect(
      formEncoding('multipart/form-data'),
      isA<MultipartWithoutBoundary>(),
    );
    expect(
      formEncoding('multipart/form-data; boundary'),
      isA<MultipartWithoutBoundary>(),
    );
    expect(
      formEncoding('Multipart/Form-Data; BOUNDARY="a b"'),
      isA<MultipartForm>(),
    );
  });

  test('reads a URL-encoded body as scribe read it in Dart', () {
    expect(
      (readUrlEncoded('a=1&b=2&a=3&=x&c&d+e=%C3%A9') as ReadUrlEncoded).fields,
      {'a': '3', 'b': '2', 'c': '', 'd e': 'é'},
    );
    for (final MapEntry(key: body, value: reason) in {
      'a=é': UrlEncodedRefusal.illegalEncoding,
      'k=%2': UrlEncodedRefusal.truncated,
      '%zz': UrlEncodedRefusal.invalidHex,
      'a=%FF': UrlEncodedRefusal.notUtf8,
      [for (var index = 0; index <= 1000; index++) 'k$index'].join('&'): UrlEncodedRefusal.tooManyFields,
    }.entries) {
      expect(
        (readUrlEncoded(body) as RefusedUrlEncoded).reason,
        reason,
        reason: body,
      );
    }
  });

  test(
    'reads a multipart body as scribe read it in Dart, whatever the chunks',
    () {
      for (final size in [1, 2, 3, 7, 1000]) {
        expect(
          read(contentType: 'multipart/form-data; boundary=XyZ', body: wire(fieldAndFile), size: size),
          'field title=A pen; file photo pen.png image/png; bytes PNG',
          reason: 'by $size',
        );
      }
    },
  );

  test('refuses a nameless part, a cut body and a field over its bound', () {
    expect(
      read(
        contentType: 'multipart/form-data; boundary=XyZ',
        body: wire(
          '--XyZ\nContent-Disposition: form-data; filename="a.txt"\n\nx\n--XyZ--\n',
        ),
        size: 5,
      ),
      'refused nameless form-data; filename="a.txt"',
    );
    expect(
      read(
        contentType: 'multipart/form-data; boundary=XyZ',
        body: wire('--XyZ\nContent-Disposition: form-data; name="a"\n\n1\n'),
        size: 5,
      ),
      'refused malformed the body ends before its closing boundary',
    );
    expect(
      read(
        contentType: 'multipart/form-data; boundary=XyZ',
        body: [
          ...wire('--XyZ\nContent-Disposition: form-data; name="a"\n\n'),
          ...List.filled(1024 * 1024 + 1, 0x78),
        ],
        size: 65536,
      ),
      'refused overBound a field over 1048576 bytes',
    );
  });

  test('refuses a parser used once closed', () {
    final parser = (formEncoding(
      'multipart/form-data; boundary=b',
    ) as MultipartForm).parser..close();
    expect(() => parser.feed([1]), throwsStateError);
  });
}
