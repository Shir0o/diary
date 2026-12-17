import 'dart:convert';
import 'dart:io' show gzip;
import 'dart:math';
import 'dart:typed_data';

import 'package:diary/services/backup_codec.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pointycastle/export.dart';

/// The cheapest parameters the reader accepts, to keep tests fast.
const fastKdf = KdfParams(memoryKib: KdfParams.minMemoryKib, iterations: 1);
const passphrase = 'correct horse battery';

/// Rebuilds [file] with its header JSON changed by [edit]; the payload bytes
/// are kept as they are.
Uint8List editHeader(
  Uint8List file,
  void Function(Map<String, dynamic> header) edit,
) {
  final headerLength = ByteData.sublistView(file, 9, 13).getUint32(0);
  final header =
      jsonDecode(utf8.decode(file.sublist(13, 13 + headerLength)))
          as Map<String, dynamic>;
  edit(header);
  final newHeader = utf8.encode(jsonEncode(header));
  final length = ByteData(4)..setUint32(0, newHeader.length);
  return Uint8List.fromList([
    ...file.sublist(0, 9),
    ...length.buffer.asUint8List(),
    ...newHeader,
    ...file.sublist(13 + headerLength),
  ]);
}

/// A JSONL-like string whose gzip output is exactly [length] bytes.
String textWithGzipLength(int length) {
  final random = Random(42);
  final buffer = StringBuffer();
  while (true) {
    buffer.write(random.nextInt(16).toRadixString(16));
    final size = gzip.encode(utf8.encode(buffer.toString())).length;
    if (size == length) return buffer.toString();
    if (size > length + 8) fail('no text with gzip length $length');
  }
}

void main() {
  late NewBackupKey created;

  setUpAll(() async {
    created = await BackupCodec.createKey(passphrase, params: fastKdf);
  });

  group('round trip', () {
    for (final entry in {
      'empty': '',
      'one byte': 'x',
      'several MB': List.generate(
        60000,
        (i) => '{"id":"$i","content":"${'n' * 40}$i"}',
      ).join('\n'),
    }.entries) {
      test(entry.key, () {
        final file = BackupCodec.encode(created.material, entry.value);
        expect(BackupCodec.decode(created.material, file), entry.value);
      });
    }

    for (final extra in [-1, 0, 1]) {
      test('gzip payload of chunk ${extra >= 0 ? '+' : ''}$extra bytes', () {
        const chunk = BackupCodec.minChunkSize;
        final text = textWithGzipLength(chunk + extra);
        final file = BackupCodec.encode(
          created.material,
          text,
          chunkSize: chunk,
        );
        expect(BackupCodec.decode(created.material, file), text);
      });
    }

    test('ciphertext hides the content', () {
      final file = BackupCodec.encode(created.material, 'Secret content');
      expect(latin1.decode(file), isNot(contains('Secret')));
      expect(file.sublist(0, 8), utf8.encode('DIARYBAK'));
      expect(file[8], 2);
    });
  });

  group('keys', () {
    test('the passphrase unwraps the data key', () async {
      final file = BackupCodec.encode(created.material, 'x');
      final unlocked = await BackupCodec.unlockWithPassphrase(
        BackupCodec.readHeader(file),
        passphrase,
      );
      expect(unlocked.dataKey, created.material.dataKey);
      expect(unlocked.keyId, created.material.keyId);
    });

    test('a wrong passphrase is reported as such', () async {
      final header = BackupCodec.readHeader(
        BackupCodec.encode(created.material, 'x'),
      );
      await expectLater(
        BackupCodec.unlockWithPassphrase(header, 'correct horse batterY'),
        throwsA(isA<WrongPassphraseException>()),
      );
    });

    test('the recovery code unwraps the data key, in any case', () async {
      final header = BackupCodec.readHeader(
        BackupCodec.encode(created.material, 'x'),
      );
      expect(
        created.recoveryCode,
        matches(RegExp(r'^[0-9A-Z]{4}(-[0-9A-Z]{4}){5}$')),
      );
      final typed = created.recoveryCode.toLowerCase().replaceAll('-', ' ');
      final unlocked = await BackupCodec.unlockWithRecoveryCode(header, typed);
      expect(unlocked.dataKey, created.material.dataKey);
    });

    test('a wrong or malformed recovery code fails', () async {
      final header = BackupCodec.readHeader(
        BackupCodec.encode(created.material, 'x'),
      );
      final code = created.recoveryCode;
      final last = code[code.length - 1];
      final wrong =
          code.substring(0, code.length - 1) + (last == 'A' ? 'B' : 'A');
      await expectLater(
        BackupCodec.unlockWithRecoveryCode(header, wrong),
        throwsA(isA<WrongPassphraseException>()),
      );
      await expectLater(
        BackupCodec.unlockWithRecoveryCode(header, 'not-a-code'),
        throwsA(isA<WrongPassphraseException>()),
      );
    });

    test('changing the passphrase re-wraps the same data key', () async {
      final changed = await BackupCodec.changePassphrase(
        created.material,
        'a different passphrase',
        params: fastKdf,
      );
      expect(changed.keyId, created.material.keyId);
      expect(changed.wrapRevision, created.material.wrapRevision + 1);

      final header = BackupCodec.readHeader(BackupCodec.encode(changed, 'x'));
      await expectLater(
        BackupCodec.unlockWithPassphrase(header, passphrase),
        throwsA(isA<WrongPassphraseException>()),
      );
      expect(
        (await BackupCodec.unlockWithPassphrase(
          header,
          'a different passphrase',
        )).dataKey,
        created.material.dataKey,
      );
      expect(
        (await BackupCodec.unlockWithRecoveryCode(
          header,
          created.recoveryCode,
        )).dataKey,
        created.material.dataKey,
      );
    });

    test('rotating the key replaces the data key and recovery code', () async {
      final rotated = await BackupCodec.rotateKey(
        created.material,
        'a rotated passphrase',
        params: fastKdf,
      );
      expect(rotated.material.keyId, isNot(created.material.keyId));
      expect(rotated.material.dataKey, isNot(created.material.dataKey));
      expect(rotated.recoveryCode, isNot(created.recoveryCode));
      expect(rotated.material.wrapRevision, created.material.wrapRevision + 1);

      final file = BackupCodec.encode(rotated.material, 'x');
      final header = BackupCodec.readHeader(file);
      await expectLater(
        BackupCodec.unlockWithPassphrase(header, passphrase),
        throwsA(isA<WrongPassphraseException>()),
      );
      await expectLater(
        BackupCodec.unlockWithRecoveryCode(header, created.recoveryCode),
        throwsA(isA<WrongPassphraseException>()),
      );
      expect(
        (await BackupCodec.unlockWithPassphrase(
          header,
          'a rotated passphrase',
        )).keyId,
        rotated.material.keyId,
      );
      expect(
        (await BackupCodec.unlockWithRecoveryCode(
          header,
          rotated.recoveryCode,
        )).keyId,
        rotated.material.keyId,
      );

      final oldFile = BackupCodec.encode(created.material, 'old');
      expect(BackupCodec.decode(created.material, oldFile), 'old');
      expect(
        () => BackupCodec.decode(created.material, file),
        throwsA(isA<BackupKeyMismatchException>()),
      );
    });

    test('NFC and NFD forms of a passphrase both unlock', () async {
      const nfcPassphrase = 'passphrase café';
      const nfdPassphrase = 'passphrase cafe\u0301';
      expect(nfdPassphrase, isNot(nfcPassphrase));

      final made = await BackupCodec.createKey(nfdPassphrase, params: fastKdf);
      final header = BackupCodec.readHeader(
        BackupCodec.encode(made.material, 'x'),
      );

      expect(
        (await BackupCodec.unlockWithPassphrase(header, nfcPassphrase)).dataKey,
        made.material.dataKey,
      );
      expect(
        (await BackupCodec.unlockWithPassphrase(header, nfdPassphrase)).dataKey,
        made.material.dataKey,
      );
    });

    test('a passphrase change normalises the new passphrase', () async {
      const nfdPassphrase = 'passphrase cafe\u0301';
      final changed = await BackupCodec.changePassphrase(
        created.material,
        nfdPassphrase,
        params: fastKdf,
      );
      final header = BackupCodec.readHeader(BackupCodec.encode(changed, 'x'));
      expect(
        (await BackupCodec.unlockWithPassphrase(
          header,
          'passphrase café',
        )).dataKey,
        created.material.dataKey,
      );
    });

    test('a backup made before normalisation still unlocks', () async {
      const nfcPassphrase = 'passphrase café';
      final made = await BackupCodec.createKey(nfcPassphrase, params: fastKdf);
      final legacy = editHeader(BackupCodec.encode(made.material, 'x'), (h) {
        final slot =
            (h['wrapped_keys'] as List).firstWhere(
                  (s) => (s as Map)['type'] == 'passphrase',
                )
                as Map;
        (slot['kdf'] as Map).remove('norm');
      });
      final header = BackupCodec.readHeader(legacy);
      expect(
        (await BackupCodec.unlockWithPassphrase(header, nfcPassphrase)).dataKey,
        made.material.dataKey,
      );
      expect(
        (await BackupCodec.unlockWithPassphrase(
          header,
          'passphrase cafe\u0301',
        )).dataKey,
        made.material.dataKey,
      );
    });

    test(
      'a legacy backup set with an NFD passphrase unlocks with NFC',
      () async {
        const nfcPassphrase = 'passphrase café';
        const nfdPassphrase = 'passphrase cafe\u0301';
        final dataKey = Uint8List.fromList(List.generate(32, (i) => i + 1));
        final keyId = BackupCodec.keyIdFor(dataKey);
        final salt = Uint8List.fromList(List.generate(16, (i) => i + 2));
        final nonce = Uint8List.fromList(List.generate(12, (i) => i + 3));
        final kek = BackupCodec.argon2idSync(
          utf8.encode(nfdPassphrase),
          salt,
          fastKdf,
        );
        final cipher = GCMBlockCipher(AESEngine())
          ..init(
            true,
            AEADParameters(
              KeyParameter(kek),
              128,
              nonce,
              Uint8List.fromList([
                ...utf8.encode('diary-v2-wrap:passphrase'),
                ...keyId,
              ]),
            ),
          );
        final material = BackupKeyMaterial(
          dataKey: dataKey,
          wrappedKeys: [
            WrappedKey(
              type: WrappedKey.passphraseType,
              kdf: {
                'alg': KdfParams.argon2id,
                'm_kib': fastKdf.memoryKib,
                't': fastKdf.iterations,
                'p': fastKdf.parallelism,
                'salt': base64.encode(salt),
              },
              nonce: nonce,
              ciphertext: cipher.process(dataKey),
            ),
          ],
          wrapRevision: 0,
        );
        final header = BackupCodec.readHeader(
          BackupCodec.encode(material, 'x'),
        );

        expect(
          (await BackupCodec.unlockWithPassphrase(
            header,
            nfcPassphrase,
          )).dataKey,
          dataKey,
        );
      },
    );

    test('a passphrase needs at least 12 characters', () async {
      expect(BackupCodec.isAcceptablePassphrase('12345678901'), isFalse);
      expect(BackupCodec.isAcceptablePassphrase('123456789012'), isTrue);
      await expectLater(
        BackupCodec.createKey('short', params: fastKdf),
        throwsArgumentError,
      );
    });

    test('another key gives a key mismatch, not garbage', () async {
      final other = await BackupCodec.createKey(passphrase, params: fastKdf);
      final file = BackupCodec.encode(other.material, 'x');
      expect(
        () => BackupCodec.decode(created.material, file),
        throwsA(isA<BackupKeyMismatchException>()),
      );
    });

    test('key material survives a storage round trip', () {
      final stored = created.material.toStorageString();
      expect(stored, isNot(contains(passphrase)));
      final restored = BackupKeyMaterial.fromStorageString(stored)!;
      expect(restored.dataKey, created.material.dataKey);
      expect(restored.wrapRevision, created.material.wrapRevision);
      expect(restored.wrappedKeys, hasLength(2));
      expect(BackupKeyMaterial.fromStorageString('garbage'), isNull);
    });

    test('toString never prints the key', () {
      expect(
        created.material.toString(),
        isNot(contains(base64.encode(created.material.dataKey))),
      );
    });
  });

  group('tampering', () {
    late Uint8List file;
    const chunk = BackupCodec.minChunkSize;

    setUp(() {
      // Three chunks: two full, one partial.
      final text = List.generate(
        3000,
        (i) => '$i:${Random(i).nextInt(1 << 30)}',
      ).join('\n');
      file = BackupCodec.encode(created.material, text, chunkSize: chunk);
      final payload = file.length - BackupCodec.readHeader(file).payloadOffset;
      expect(payload, greaterThan(2 * (chunk + 16)));
    });

    Matcher corrupt() => throwsA(isA<CorruptBackupException>());

    test('a flipped magic byte', () {
      file[0] ^= 1;
      expect(() => BackupCodec.decode(created.material, file), corrupt());
    });

    test('a changed header value', () {
      final edited = editHeader(file, (h) => h['wrap_rev'] = 7);
      expect(() => BackupCodec.decode(created.material, edited), corrupt());
    });

    test('a flipped wrapped key byte', () async {
      final edited = editHeader(file, (h) {
        final slot = (h['wrapped_keys'] as List).first as Map;
        final ct = base64.decode(slot['ct'] as String)..[0] ^= 1;
        slot['ct'] = base64.encode(ct);
      });
      await expectLater(
        BackupCodec.unlockWithPassphrase(
          BackupCodec.readHeader(edited),
          passphrase,
        ),
        throwsA(isA<WrongPassphraseException>()),
      );
      expect(() => BackupCodec.decode(created.material, edited), corrupt());
    });

    test('unlockAndVerify rejects a tampered recovery slot', () async {
      // The passphrase slot still unwraps, but the header no longer matches
      // the payload AAD, so nothing from this file may be stored.
      final edited = editHeader(file, (h) {
        final slot =
            (h['wrapped_keys'] as List).firstWhere(
                  (s) => (s as Map)['type'] == 'recovery',
                )
                as Map;
        final ct = base64.decode(slot['ct'] as String)..[0] ^= 1;
        slot['ct'] = base64.encode(ct);
      });
      await BackupCodec.unlockWithPassphrase(
        BackupCodec.readHeader(edited),
        passphrase,
      );
      await expectLater(
        BackupCodec.unlockAndVerify(edited, passphrase),
        throwsA(isA<CorruptBackupException>()),
      );
      final material = await BackupCodec.unlockAndVerify(file, passphrase);
      expect(material.wrapDigest, created.material.wrapDigest);
      final viaCode = await BackupCodec.unlockAndVerify(
        file,
        created.recoveryCode,
        recoveryCode: true,
      );
      expect(viaCode.keyId, created.material.keyId);
    });

    test('a flipped byte in any chunk', () {
      final start = BackupCodec.readHeader(file).payloadOffset;
      for (final offset in [start, start + chunk + 20, file.length - 1]) {
        final copy = Uint8List.fromList(file)..[offset] ^= 1;
        expect(() => BackupCodec.decode(created.material, copy), corrupt());
      }
    });

    test('truncation, a dropped chunk, reordering and appended bytes', () {
      final start = BackupCodec.readHeader(file).payloadOffset;
      const size = chunk + 16;
      final first = file.sublist(start, start + size);
      final second = file.sublist(start + size, start + 2 * size);
      final rest = file.sublist(start + 2 * size);
      final head = file.sublist(0, start);
      for (final variant in [
        file.sublist(0, file.length - 1),
        file.sublist(0, start + 2 * size),
        Uint8List.fromList([...head, ...first, ...rest]),
        Uint8List.fromList([...head, ...second, ...first, ...rest]),
        Uint8List.fromList([...file, 0]),
        Uint8List.fromList([...file, ...rest]),
      ]) {
        expect(() => BackupCodec.decode(created.material, variant), corrupt());
      }
    });

    test('a newer format is unsupported', () {
      file[8] = 3;
      expect(
        () => BackupCodec.readHeader(file),
        throwsA(isA<UnsupportedBackupFormatException>()),
      );
    });

    test('KDF and chunk parameters outside the bounds are rejected', () {
      void Function(Map<String, dynamic>) setKdf(String key, Object value) =>
          (h) => ((h['wrapped_keys'] as List).first as Map)['kdf'][key] = value;
      for (final edit in [
        setKdf('m_kib', KdfParams.maxMemoryKib + 1),
        setKdf('m_kib', KdfParams.minMemoryKib - 1),
        setKdf('t', 0),
        setKdf('t', 11),
        setKdf('p', 5),
        setKdf('alg', 'pbkdf2-sha256'),
        (Map<String, dynamic> h) => h['payload']['chunk'] = 1024,
        (Map<String, dynamic> h) =>
            h['payload']['chunk'] = BackupCodec.maxChunkSize + 1,
        (Map<String, dynamic> h) => h['payload']['compression'] = 'none',
      ]) {
        expect(() => BackupCodec.readHeader(editHeader(file, edit)), corrupt());
      }
    });

    test('an oversized header length is rejected', () {
      ByteData.sublistView(file, 9, 13).setUint32(0, 1 << 30);
      expect(() => BackupCodec.readHeader(file), corrupt());
    });
  });

  group('KDF vectors', () {
    test('RFC 9106 Argon2id test vector', () {
      final tag = BackupCodec.argon2idSync(
        Uint8List.fromList(List.filled(32, 1)),
        Uint8List.fromList(List.filled(16, 2)),
        const KdfParams(memoryKib: 32, iterations: 3, parallelism: 4),
        key: Uint8List.fromList(List.filled(8, 3)),
        associatedData: Uint8List.fromList(List.filled(12, 4)),
      );
      expect(
        tag.map((b) => b.toRadixString(16).padLeft(2, '0')).join(),
        '0d640df58d78766c08c037a34a8b53c9'
        'd01ef0452d75b65eb52520e96b01e659',
      );
    });

    test('the bounds stay phone-sized and include the defaults', () {
      expect(KdfParams.maxMemoryKib, 64 * 1024);
      expect(KdfParams.maxIterations, 4);
      expect(const KdfParams().withinBounds, isTrue);
    });

    test('a passphrase change changes the wrap digest', () async {
      final changed = await BackupCodec.changePassphrase(
        created.material,
        'another long passphrase',
        params: fastKdf,
      );
      expect(changed.wrapDigest, isNot(created.material.wrapDigest));
      expect(changed.keyId, created.material.keyId);
    });

    test('the KDF refuses parameters outside the bounds', () {
      expect(
        () => BackupCodec.deriveArgon2id(
          [1],
          List.filled(16, 0),
          const KdfParams(memoryKib: 1024),
        ),
        throwsArgumentError,
      );
    });

    test('MD5 matches the known empty-input digest', () {
      expect(
        BackupCodec.md5Hex(Uint8List(0)),
        'd41d8cd98f00b204e9800998ecf8427e',
      );
    });
  });
}
