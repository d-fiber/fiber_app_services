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

import 'package:fiber_backend_services/src/engine/kit.dart';
import 'package:test/test.dart';

const temporary = AwsKeys(accessKeyId: 'AKID', secretAccessKey: 'sekret/+=', sessionToken: 'tok en');

const example = AwsKeys(
  accessKeyId: 'AKIDEXAMPLE',
  secretAccessKey: 'wJalrXUtnFEMI/K7MDENG+bPxRfiCYEXAMPLEKEY',
);

final referenceTime = DateTime.utc(2026, 10, 3, 14, 25, 7, 999);

final referenceUri = Uri.parse(
  'https://example.amazonaws.com:8443/a%20b/c+d/%C3%A9t%C3%A9/~x*y'
  '?b=2&a=1&a=0&c=x+y&d=%2B&e&f=&g=a%3Db',
);

const referenceHeaders = {
  'X-Amz-Meta-Note': '  a   b  c ',
  'Content-Type': 'text/plain',
  'range': 'bytes=0-9',
};

void main() {
  test('signs the headers scribe signed in pure Dart', () {
    const authorization =
        'AWS4-HMAC-SHA256 Credential=AKID/20261003/eu-west-3/s3/aws4_request, '
        'SignedHeaders=content-type;host;range;x-amz-date;x-amz-meta-note;'
        'x-amz-security-token, '
        'Signature=37696cc78540244aaba001094528e69c40e4b2672e54925cecfb381562fa5777';
    const signer = AwsRequestSigner(region: 'eu-west-3', service: 's3');
    final headers = signer.sign(
      method: 'put',
      uri: referenceUri,
      headers: referenceHeaders,
      payloadHash: sha256Hex(utf8.encode('body')),
      keys: temporary,
      at: referenceTime,
    );
    expect(headers.entries.map((entry) => [entry.key, entry.value]), [
      ['content-type', 'text/plain'],
      ['range', 'bytes=0-9'],
      ['x-amz-date', '20261003T142507Z'],
      ['x-amz-meta-note', 'a b c'],
      ['x-amz-security-token', 'tok en'],
      ['authorization', authorization],
    ]);
  });

  test('matches the get-vanilla case of the AWS test suite', () {
    const signer = AwsRequestSigner(region: 'us-east-1', service: 'service');
    final headers = signer.sign(
      method: 'GET',
      uri: Uri.https('example.amazonaws.com', '/'),
      headers: const {},
      payloadHash: sha256Hex(const []),
      keys: example,
      at: DateTime.utc(2015, 8, 30, 12, 36),
    );
    expect(
      headers['authorization'],
      endsWith(
        'Signature=5fa00fa31553b73ebf1942676e86291e8372ff2a2260956d9b8aae1d763fbf31',
      ),
    );
  });

  test('presigns the addresses scribe presigned in pure Dart', () {
    const signer = AwsRequestSigner(region: 'eu-west-3', service: 's3');
    final address = signer.presign(
      method: 'GET',
      uri: referenceUri,
      keys: temporary,
      at: referenceTime,
      expires: const Duration(minutes: 15, milliseconds: 700),
    );
    expect(
      '$address',
      'https://example.amazonaws.com:8443/a%20b/c+d/%C3%A9t%C3%A9/~x*y'
          '?b=2&a=0&c=x%20y&d=%2B&e=&f=&g=a%3Db&X-Amz-Algorithm=AWS4-HMAC-SHA256'
          '&X-Amz-Credential=AKID%2F20261003%2Feu-west-3%2Fs3%2Faws4_request'
          '&X-Amz-Date=20261003T142507Z&X-Amz-Expires=900'
          '&X-Amz-SignedHeaders=host&X-Amz-Security-Token=tok%20en'
          '&X-Amz-Signature=f74b340fc77691f47c66ee744cc1c67fed8ad45cfc2ef0f54d9c4d509a9d0c7b',
    );
    final local =
        const AwsRequestSigner(
          region: 'eu-west-3',
          service: 's3',
          isPathEncodedTwice: false,
        ).presign(
          method: 'GET',
          uri: Uri.parse(
            'http://127.0.0.1:59402/fiber-test/dir//key.txt?uploads',
          ),
          keys: example,
          at: referenceTime,
          expires: const Duration(minutes: 15, milliseconds: 700),
        );
    expect(
      local.queryParameters['X-Amz-Signature'],
      'e4010c73154053f513e6856f2e98ba1dee15071fde7595165c6f2c1ef358166e',
    );
  });

  test('refuses a presigned address under one second or over seven days', () {
    const signer = AwsRequestSigner(region: 'us-east-1', service: 's3');
    for (final expires in const [
      Duration(microseconds: 999999),
      Duration(days: 7, microseconds: 1),
    ]) {
      expect(
        () => signer.presign(
          method: 'GET',
          uri: Uri.https('bucket.s3.amazonaws.com', '/key'),
          keys: example,
          at: referenceTime,
          expires: expires,
        ),
        throwsArgumentError,
        reason: '$expires',
      );
    }
  });

  test('builds the Cloud Storage requests scribe built in pure Dart', () {
    final request = googleUrlRequest(
      bucket: 'my-bucket',
      object: 'dir/é ü/日本.txt',
      email: 'signer+x@p.iam.gserviceaccount.com',
      at: referenceTime,
      expires: const Duration(hours: 1, microseconds: 5),
    );
    expect(
      request.path,
      '/my-bucket/dir/%C3%A9%20%C3%BC/%E6%97%A5%E6%9C%AC.txt',
    );
    expect(
      request.query,
      'X-Goog-Algorithm=GOOG4-RSA-SHA256&X-Goog-Credential=signer%2Bx%40p.iam.'
      'gserviceaccount.com%2F20261003%2Fauto%2Fstorage%2Fgoog4_request'
      '&X-Goog-Date=20261003T142507Z&X-Goog-Expires=3600'
      '&X-Goog-SignedHeaders=host',
    );
    expect(
      googleStringToSign(request.text, referenceTime),
      'GOOG4-RSA-SHA256\n20261003T142507Z\n20261003/auto/storage/goog4_request\n'
      '051bd09efc8e59c3240d3e21fb9684cf252da6ee8ca8f345d49d5f4ea8ab76ed',
    );
    expect(
      () => googleUrlRequest(
        bucket: 'b',
        object: 'o',
        email: 'e',
        at: referenceTime,
        expires: const Duration(days: 8),
      ),
      throwsArgumentError,
    );
  });

  test(
    'hashes a payload as scribe hashed it in pure Dart',
    () => expect(
      sha256Hex(utf8.encode('abc')),
      'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
    ),
  );
}
