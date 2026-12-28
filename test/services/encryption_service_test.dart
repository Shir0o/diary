import 'dart:convert';

import 'package:diary/services/encryption_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class MockSecureStorage extends Mock implements FlutterSecureStorage {}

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

    test('default storage never resets or migrates on Keystore errors', () {
      final options = EncryptionKeyService.defaultStorage.aOptions.toMap();

      expect(options['resetOnError'], 'false');
      // Runs on any cipher-setup error, not only algorithm changes, and can
      // replace the wrapped key.
      expect(options['migrateOnAlgorithmChange'], 'false');
      expect(options['migrateWithBackup'], 'false');
      // Same algorithms as v0.5.0, so no migration is ever needed.
      expect(
        options['keyCipherAlgorithm'],
        AndroidOptions.defaultOptions.toMap()['keyCipherAlgorithm'],
      );
      expect(
        options['storageCipherAlgorithm'],
        AndroidOptions.defaultOptions.toMap()['storageCipherAlgorithm'],
      );
    });

    test('default storage keeps iOS keys out of device backups', () {
      final options = EncryptionKeyService.defaultStorage.iOptions.toMap();

      expect(options['accessibility'], 'unlocked_this_device');
      expect(options['synchronizable'], 'false');
    });

    test('migrates a legacy key to this-device-only storage safely', () async {
      final storage = MockSecureStorage();
      final values = <String, String>{
        EncryptionKeyService.legacyStorageKey: 'legacy-key',
      };
      when(() => storage.read(key: any(named: 'key'))).thenAnswer(
        (invocation) async => values[invocation.namedArguments[#key] as String],
      );
      when(
        () => storage.write(
          key: any(named: 'key'),
          value: any(named: 'value'),
        ),
      ).thenAnswer((invocation) async {
        values[invocation.namedArguments[#key] as String] =
            invocation.namedArguments[#value] as String;
      });
      when(() => storage.delete(key: any(named: 'key'))).thenAnswer((
        invocation,
      ) async {
        values.remove(invocation.namedArguments[#key] as String);
      });

      final key = await EncryptionKeyService(
        storage: storage,
      ).getOrCreateKey(encryptedDatabaseExists: true);

      expect(key, 'legacy-key');
      expect(values[EncryptionKeyService.storageKey], 'legacy-key');
      expect(
        values.containsKey(EncryptionKeyService.legacyStorageKey),
        isFalse,
      );
    });

    test('a failed migration keeps the legacy key usable', () async {
      final storage = MockSecureStorage();
      when(
        () => storage.read(key: EncryptionKeyService.storageKey),
      ).thenAnswer((_) async => null);
      when(
        () => storage.read(key: EncryptionKeyService.legacyStorageKey),
      ).thenAnswer((_) async => 'legacy-key');
      when(
        () => storage.write(
          key: any(named: 'key'),
          value: any(named: 'value'),
        ),
      ).thenThrow(PlatformException(code: 'keychain'));

      final key = await EncryptionKeyService(
        storage: storage,
      ).getOrCreateKey(encryptedDatabaseExists: true);

      expect(key, 'legacy-key');
      verifyNever(
        () => storage.delete(key: EncryptionKeyService.legacyStorageKey),
      );
    });

    test('a mismatched migration read-back keeps the legacy key', () async {
      final storage = MockSecureStorage();
      var primaryReads = 0;
      when(
        () => storage.read(key: EncryptionKeyService.storageKey),
      ).thenAnswer((_) async => primaryReads++ == 0 ? null : 'corrupt');
      when(
        () => storage.read(key: EncryptionKeyService.legacyStorageKey),
      ).thenAnswer((_) async => 'legacy-key');
      when(
        () => storage.write(
          key: any(named: 'key'),
          value: any(named: 'value'),
        ),
      ).thenAnswer((_) async {});
      when(
        () => storage.delete(key: any(named: 'key')),
      ).thenAnswer((_) async {});

      final key = await EncryptionKeyService(
        storage: storage,
      ).getOrCreateKey(encryptedDatabaseExists: true);

      expect(key, 'legacy-key');
      verify(
        () => storage.delete(key: EncryptionKeyService.storageKey),
      ).called(1);
      verifyNever(
        () => storage.delete(key: EncryptionKeyService.legacyStorageKey),
      );
    });

    test('resetStorage clears storage through a resetting instance', () async {
      final options = EncryptionKeyService.resettingStorage.aOptions.toMap();
      expect(options['resetOnError'], 'true');
      expect(options['migrateOnAlgorithmChange'], 'false');

      final storage = MockSecureStorage();
      final reset = MockSecureStorage();
      when(() => reset.deleteAll()).thenAnswer((_) async {});
      await EncryptionKeyService(
        storage: storage,
        resetStorage: reset,
      ).resetStorage();

      verify(() => reset.deleteAll()).called(1);
      verifyZeroInteractions(storage);
    });

    test('a failed reset is reported as unavailable', () async {
      final reset = MockSecureStorage();
      when(
        () => reset.deleteAll(),
      ).thenThrow(PlatformException(code: 'keystore'));

      await expectLater(
        EncryptionKeyService(
          storage: MockSecureStorage(),
          resetStorage: reset,
        ).resetStorage(),
        throwsA(isA<KeyUnavailableException>()),
      );
    });

    test('a read that throws creates no key', () async {
      final storage = MockSecureStorage();
      when(
        () => storage.read(key: EncryptionKeyService.storageKey),
      ).thenThrow(PlatformException(code: 'keystore'));
      final service = EncryptionKeyService(storage: storage);

      await expectLater(
        service.getOrCreateKey(),
        throwsA(isA<KeyUnavailableException>()),
      );
      verifyNever(
        () => storage.write(
          key: any(named: 'key'),
          value: any(named: 'value'),
        ),
      );
    });

    test(
      'a missing key with an encrypted database is reported as lost',
      () async {
        final service = EncryptionKeyService();

        await expectLater(
          service.getOrCreateKey(encryptedDatabaseExists: true),
          throwsA(isA<KeyLostException>()),
        );
        expect(store, isEmpty);
      },
    );

    test('an existing key is returned even when the database exists', () async {
      store[EncryptionKeyService.storageKey] = 'existing';
      final service = EncryptionKeyService();

      expect(
        await service.getOrCreateKey(encryptedDatabaseExists: true),
        'existing',
      );
    });

    test('a key that does not read back is not used', () async {
      final storage = MockSecureStorage();
      when(
        () => storage.read(key: EncryptionKeyService.storageKey),
      ).thenAnswer((_) async => null);
      when(
        () => storage.write(
          key: EncryptionKeyService.storageKey,
          value: any(named: 'value'),
        ),
      ).thenAnswer((_) async {});
      final service = EncryptionKeyService(storage: storage);

      await expectLater(
        service.getOrCreateKey(),
        throwsA(isA<KeyUnavailableException>()),
      );
    });

    test('a failed write is reported as unavailable', () async {
      final storage = MockSecureStorage();
      when(
        () => storage.read(key: EncryptionKeyService.storageKey),
      ).thenAnswer((_) async => null);
      when(
        () => storage.write(
          key: EncryptionKeyService.storageKey,
          value: any(named: 'value'),
        ),
      ).thenThrow(PlatformException(code: 'keystore'));
      final service = EncryptionKeyService(storage: storage);

      await expectLater(
        service.getOrCreateKey(),
        throwsA(isA<KeyUnavailableException>()),
      );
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
