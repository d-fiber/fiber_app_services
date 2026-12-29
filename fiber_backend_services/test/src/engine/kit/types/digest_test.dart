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
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:fiber_backend_services/src/engine/kit.dart';
import 'package:test/test.dart';

/// The messages of the NIST examples of FIPS 180, with one million `a`.
final List<List<int>> nistMessages = [
  const [],
  utf8.encode('abc'),
  utf8.encode('abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq'),
  utf8.encode(
    'abcdefghbcdefghicdefghijdefghijkefghijklfghijklmghijklmn'
    'hijklmnoijklmnopjklmnopqklmnopqrlmnopqrsmnopqrstnopqrstu',
  ),
  List<int>.filled(1000000, 0x61),
];

/// The SHA-256 of [nistMessages] the NIST publishes.
const List<String> nistSha256 = [
  'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
  'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
  '248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1',
  'cf5b16a778af8380036ce59e7b0492370b249b11e8f07a51afac45037afee9d1',
  'cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0',
];

/// The SHA-1 of [nistMessages] the NIST publishes, in upper case.
const List<String> nistSha1 = [
  'DA39A3EE5E6B4B0D3255BFEF95601890AFD80709',
  'A9993E364706816ABA3E25717850C26C9CD0D89D',
  '84983E441C3BD26EBAAE4AA1F95129E5E54670F1',
  'A49B2446A02C645BF419F995B67091253A04A259',
  '34AA973CD4C4DAA4F61EEB2BDBAD27316534016F',
];

/// Bytes of a random length up to [max], drawn from [random].
Uint8List randomBytes({required Random random, required int max}) =>
    Uint8List.fromList(List<int>.generate(random.nextInt(max + 1), (_) => random.nextInt(256)));

/// A random text of up to [max] characters, from ASCII to emoji.
String randomText({required Random random, required int max}) {
  const alphabet = ['a', 'Z', '0', ':', ' ', 'é', '€', '漢', '😀', '\n', '\u0000'];
  return List<String>.generate(random.nextInt(max + 1), (_) => alphabet[random.nextInt(alphabet.length)]).join();
}

/// Whether [answer] lists [suffix], as `BreachedPasswords` of scribe read
/// it in Dart before the kit did.
bool dartListed({required String answer, required String suffix}) {
  for (final line in const LineSplitter().convert(answer)) {
    final colon = line.indexOf(':');
    if (colon < 0 || line.substring(0, colon) != suffix) continue;
    return (int.tryParse(line.substring(colon + 1).trim()) ?? 0) > 0;
  }
  return false;
}

void main() {
  group('the NIST vectors', () {
    test('hash with SHA-256 as the NIST and package:crypto do', () {
      // Arrange
      final expected = nistMessages.map((message) => crypto.sha256.convert(message).toString()).toList();

      // Act
      final digests = nistMessages.map(sha256Hex).toList();
      final raw = nistMessages.map(sha256Digest).toList();

      // Assert
      expect(digests, nistSha256);
      expect(expected, nistSha256);
      expect(raw, nistMessages.map((message) => crypto.sha256.convert(message).bytes).toList());
    });

    test('hash with SHA-1 as the NIST and package:crypto do', () {
      // Arrange
      final passwords = nistMessages.map(utf8.decode).toList();

      // Act
      final ranges = passwords.map(BreachRange.of).toList();

      // Assert
      expect(ranges.map((range) => '${range.prefix}${range.suffix}').toList(), nistSha1);
      expect(nistMessages.map((message) => crypto.sha1.convert(message).toString().toUpperCase()).toList(), nistSha1);
    });

    test('sign the RFC 4231 vectors with HMAC-SHA256', () {
      // Arrange
      final keys = [
        List<int>.filled(20, 0x0b),
        utf8.encode('Jefe'),
        List<int>.filled(20, 0xaa),
        List<int>.filled(131, 0xaa),
      ];
      final messages = [
        utf8.encode('Hi There'),
        utf8.encode('what do ya want for nothing?'),
        List<int>.filled(50, 0xdd),
        utf8.encode('Test Using Larger Than Block-Size Key - Hash Key First'),
      ];

      // Act
      final signatures = [for (var at = 0; at < keys.length; at++) hmacSha256Hex(message: messages[at], key: keys[at])];

      // Assert
      expect(signatures, [
        'b0344c61d8db38535ca8afceaf0bf12b881dc200c9833da726e9376c2e32cff7',
        '5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843',
        '773ea91e36800e46854db8ebd09181a72959098b3ef8c122d9635514ced565fe',
        '60e431591ee0b67f0d8a26aacbf5b77f8e0bc6213728c5140546040f0ee37f54',
      ]);
    });
  });

  group('random inputs', () {
    test('hash and sign the same bytes as package:crypto', () {
      // Arrange
      final random = Random(20261214);
      final inputs = [for (var at = 0; at < 3000; at++) randomBytes(random: random, max: at < 2000 ? 300 : 70000)];
      final keys = inputs.map((_) => randomBytes(random: random, max: 200)).toList();

      // Act
      final mismatches = [
        for (var at = 0; at < inputs.length; at++)
          if (sha256Hex(inputs[at]) != crypto.sha256.convert(inputs[at]).toString() ||
              !_same(a: sha256Digest(inputs[at]), b: crypto.sha256.convert(inputs[at]).bytes) ||
              !_same(
                a: hmacSha256(message: inputs[at], key: keys[at]),
                b: crypto.Hmac(crypto.sha256, keys[at]).convert(inputs[at]).bytes,
              ) ||
              hmacSha256Hex(message: inputs[at], key: keys[at]) !=
                  crypto.Hmac(crypto.sha256, keys[at]).convert(inputs[at]).toString())
            at,
      ];

      // Assert
      expect(mismatches, isEmpty);
    });

    test('hash parts cut anywhere as package:crypto hashes the whole', () {
      // Arrange
      final random = Random(1214);
      final files = [for (var at = 0; at < 300; at++) randomBytes(random: random, max: 200000)];

      // Act
      final mismatches = <int>[];
      for (var at = 0; at < files.length; at++) {
        final file = files[at];
        final hash = Sha256Stream();
        var start = 0;
        while (start < file.length) {
          final end = min(file.length, start + random.nextInt(70000));
          hash.add(Uint8List.sublistView(file, start, end));
          start = end;
        }
        if (hash.finish() != crypto.sha256.convert(file).toString()) mismatches.add(at);
      }

      // Assert
      expect(mismatches, isEmpty);
    });

    test('split the SHA-1 of a password as package:crypto does', () {
      // Arrange
      final random = Random(42);
      final passwords = [for (var at = 0; at < 3000; at++) randomText(random: random, max: 64)];

      // Act
      final mismatches = [
        for (final password in passwords)
          if (_rangeText(BreachRange.of(password)) !=
              crypto.sha1.convert(utf8.encode(password)).toString().toUpperCase())
            password,
      ];

      // Assert
      expect(mismatches, isEmpty);
    });

    test('read an answer of the service as scribe read it in Dart', () {
      // Arrange
      final random = Random(7);
      const suffixes = ['ABC', 'AB', '', 'é'];
      const counts = ['1', '0', ' 3 ', '+2', '0x1', '-1', 'x', '', '99999999999999999999', '\u00a07'];
      const ends = ['\n', '\r\n', '\r', '\n\n', '\r\r\n'];
      final answers = [
        for (var at = 0; at < 4000; at++)
          [
            for (var line = random.nextInt(6); line > 0; line--)
              [
                suffixes[random.nextInt(suffixes.length)],
                if (random.nextBool()) ':',
                counts[random.nextInt(counts.length)],
                if (random.nextInt(4) == 0) ':9',
              ].join(),
          ].join(ends[random.nextInt(ends.length)]),
      ];

      // Act
      final mismatches = [
        for (final answer in answers)
          for (final suffix in suffixes)
            if (isBreachListed(answer, suffix: suffix) != dartListed(answer: answer, suffix: suffix))
              '$suffix in ${jsonEncode(answer)}',
      ];

      // Assert
      expect(mismatches, isEmpty);
    });
  });

  test('refuses a hash used after it ended', () {
    // Arrange
    final hash = Sha256Stream()
      ..add(utf8.encode('abc'))
      ..finish();

    // Act
    void addAgain() => hash.add(const [1]);

    // Assert
    expect(addAgain, throwsStateError);
    hash.close();
  });
}

/// The digits of [range], its prefix then its suffix.
String _rangeText(BreachRange range) => '${range.prefix}${range.suffix}';

/// Whether [a] and [b] hold the same bytes.
bool _same({required List<int> a, required List<int> b}) {
  if (a.length != b.length) return false;
  for (var at = 0; at < a.length; at++) {
    if (a[at] != b[at]) return false;
  }
  return true;
}
