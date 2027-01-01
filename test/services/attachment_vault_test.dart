import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:diary/services/attachment_vault.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final deviceKey = base64.encode(List<int>.generate(32, (i) => i + 1));
  final otherDeviceKey = base64.encode(List<int>.generate(32, (i) => i + 101));
  late Directory tempDir;

  setUp(() async {
    AttachmentVault.configuredKey = deviceKey;
    tempDir = await Directory.systemTemp.createTemp('attachment_vault_test');
  });

  tearDown(() async {
    AttachmentVault.configuredKey = null;
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  test('AES-GCM envelope encrypts, authenticates, and rejects tampering', () {
    final cipher = AttachmentCipher.fromDeviceKey(deviceKey);
    final plaintext = Uint8List.fromList(
      utf8.encode('sensitive diary photo bytes \x00\xff'),
    );

    final encrypted = cipher.encrypt(plaintext);
    expect(AttachmentCipher.isEncryptedPayload(encrypted), isTrue);
    expect(
      utf8.decode(encrypted, allowMalformed: true),
      isNot(contains('sensitive')),
    );
    expect(cipher.decrypt(encrypted), plaintext);

    // A fresh nonce means the same plaintext encrypts differently.
    expect(cipher.encrypt(plaintext), isNot(equals(encrypted)));

    final wrongKey = AttachmentCipher.fromDeviceKey(otherDeviceKey);
    expect(
      () => wrongKey.decrypt(encrypted),
      throwsA(isA<AttachmentCipherException>()),
    );

    final tampered = Uint8List.fromList(encrypted);
    tampered[tampered.length - 1] ^= 0x01;
    expect(
      () => cipher.decrypt(tampered),
      throwsA(isA<AttachmentCipherException>()),
    );
  });

  test(
    'writeEncrypted and encryptFileInPlace leave no plaintext copy',
    () async {
      final vault = AttachmentVault(
        documentsDirectory: () async => tempDir,
        temporaryDirectory: () async => tempDir,
      );
      final original = <int>[1, 2, 3, 4, 5, 250, 251];
      final written = File('${tempDir.path}/entry_images/written.jpg');
      await vault.writeEncrypted(written.path, original);

      expect(await vault.isEncryptedFile(written.path), isTrue);
      expect(await written.readAsBytes(), isNot(equals(original)));
      expect(await vault.readBytes(written.path), original);

      final legacy = File('${tempDir.path}/entry_recordings/legacy.m4a');
      await legacy.create(recursive: true);
      await legacy.writeAsBytes(original);

      await vault.encryptFileInPlace(legacy.path);

      expect(await vault.isEncryptedFile(legacy.path), isTrue);
      expect(await legacy.readAsBytes(), isNot(equals(original)));
      expect(await vault.readBytes(legacy.path), original);
      expect(
        tempDir
            .listSync(recursive: true)
            .whereType<File>()
            .where((file) => file.path.endsWith('.tmp')),
        isEmpty,
      );
    },
  );

  test('readBytes returns legacy plaintext unchanged', () async {
    final vault = AttachmentVault(documentsDirectory: () async => tempDir);
    final legacy = File('${tempDir.path}/legacy.jpg');
    await legacy.writeAsBytes([9, 8, 7]);

    expect(await vault.isEncryptedFile(legacy.path), isFalse);
    expect(await vault.readBytes(legacy.path), [9, 8, 7]);
  });

  test(
    'migrateLegacyAttachments encrypts attachment folders in place',
    () async {
      final vault = AttachmentVault(documentsDirectory: () async => tempDir);
      final image = File('${tempDir.path}/entry_images/photo.jpg');
      final recording = File('${tempDir.path}/entry_recordings/voice.m4a');
      final alreadyEncrypted = File('${tempDir.path}/entry_images/current.jpg');
      final unrelated = File('${tempDir.path}/notes.txt');
      await image.create(recursive: true);
      await recording.create(recursive: true);
      await image.writeAsBytes([1, 2, 3]);
      await recording.writeAsBytes([4, 5, 6]);
      await vault.writeEncrypted(alreadyEncrypted.path, [7, 8, 9]);
      await unrelated.writeAsBytes([10, 11, 12]);
      final currentBefore = await alreadyEncrypted.readAsBytes();

      final migrated = await vault.migrateLegacyAttachments();

      expect(migrated, 2);
      expect(await vault.isEncryptedFile(image.path), isTrue);
      expect(await vault.isEncryptedFile(recording.path), isTrue);
      expect(await vault.readBytes(image.path), [1, 2, 3]);
      expect(await vault.readBytes(recording.path), [4, 5, 6]);
      expect(await alreadyEncrypted.readAsBytes(), currentBefore);
      expect(await vault.isEncryptedFile(unrelated.path), isFalse);
    },
  );

  test('materializeForPlayback writes a temp plaintext copy', () async {
    final vault = AttachmentVault(
      documentsDirectory: () async => tempDir,
      temporaryDirectory: () async => tempDir,
    );
    final recording = File('${tempDir.path}/entry_recordings/voice.m4a');
    await vault.writeEncrypted(recording.path, [1, 2, 3]);
    final playbackDir = Directory('${tempDir.path}/playback');

    final playbackPath = await vault.materializeForPlayback(
      recording.path,
      targetDirectory: playbackDir,
    );

    expect(playbackPath, isNot(recording.path));
    expect(await File(playbackPath).readAsBytes(), [1, 2, 3]);
    expect(await vault.isEncryptedFile(recording.path), isTrue);

    final legacy = File('${tempDir.path}/entry_recordings/legacy.m4a');
    await legacy.writeAsBytes([4, 5, 6]);
    expect(await vault.materializeForPlayback(legacy.path), legacy.path);
  });
}
