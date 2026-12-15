import 'dart:convert';

import 'package:diary/services/encryption_service.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('EncryptionKeyService', () {
    late Map<String, String> store;

    setUp(() {
      store = {};
      FlutterSecureStorage.setMockInitialValues(store);
    });

    test('creates and persists a 256-bit key', () async {
      final service = EncryptionKeyService();

      final first = await service.getOrCreateKey();
      final second = await service.getOrCreateKey();

      expect(first, isNotEmpty);
      expect(base64.decode(first), hasLength(32));
      expect(second, first);
      expect(store[EncryptionKeyService.storageKey], first);
    });

    test('deleteKey removes the stored key', () async {
      final service = EncryptionKeyService();
      final first = await service.getOrCreateKey();

      await service.deleteKey();

      expect(store.containsKey(EncryptionKeyService.storageKey), isFalse);
      final regenerated = await service.getOrCreateKey();
      expect(regenerated, isNot(first));
    });
  });

  group('BackupCipher', () {
    final key = base64Encode(List<int>.generate(32, (index) => index));

    test('round-trips plaintext with AES-256-GCM', () {
      final cipher = BackupCipher(key);
      const plaintext = '{"title":"Secret entry"}';

      final encrypted = cipher.encrypt(plaintext);

      expect(encrypted, contains('AES-256-GCM'));
      expect(encrypted, isNot(contains('Secret entry')));
      expect(cipher.decryptOrLegacy(encrypted), plaintext);
      expect(BackupCipher.isEncryptedPayload(encrypted), isTrue);
    });

    test('uses a fresh IV for each encryption', () {
      final cipher = BackupCipher(key);

      final first = cipher.encrypt('same');
      final second = cipher.encrypt('same');

      expect(first, isNot(second));
    });

    test('passes through legacy plaintext backups', () {
      final cipher = BackupCipher(key);
      const legacy = '{"id":"1","title":"Legacy"}';

      expect(BackupCipher.isEncryptedPayload(legacy), isFalse);
      expect(cipher.decryptOrLegacy(legacy), legacy);
    });

    test('treats a legacy entry with envelope-like keys as plaintext', () {
      final cipher = BackupCipher(key);
      const legacy = '{"id":"1","v":1,"alg":"AES-256-GCM","iv":"x","data":"y"}';

      expect(BackupCipher.isEncryptedPayload(legacy), isFalse);
      expect(cipher.decryptOrLegacy(legacy), legacy);
    });

    test('fails to decrypt with a different key', () {
      final encrypted = BackupCipher(key).encrypt('secret');
      final wrongKey = base64Encode(List<int>.generate(32, (_) => 7));

      expect(
        () => BackupCipher(wrongKey).decryptOrLegacy(encrypted),
        throwsA(anything),
      );
    });
  });
}
