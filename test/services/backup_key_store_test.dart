import 'package:diary/services/backup_codec.dart';
import 'package:diary/services/backup_key_store.dart';
import 'package:diary/services/encryption_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class MockSecureStorage extends Mock implements FlutterSecureStorage {}

void main() {
  group('BackupKeyStore', () {
    test(
      'migrates a legacy backup key and delete removes both items',
      () async {
        final storage = MockSecureStorage();
        final legacyMaterial = BackupKeyMaterial(
          dataKey: Uint8List(32),
          wrappedKeys: const [],
          wrapRevision: 0,
        ).toStorageString();
        final values = <String, String>{
          BackupKeyStore.legacyStorageKey: legacyMaterial,
        };
        when(() => storage.read(key: any(named: 'key'))).thenAnswer(
          (invocation) async =>
              values[invocation.namedArguments[#key] as String],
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

        final store = BackupKeyStore(storage: storage);
        final material = await store.read();

        expect(material, isNotNull);
        expect(values[BackupKeyStore.storageKey], legacyMaterial);
        expect(values.containsKey(BackupKeyStore.legacyStorageKey), isFalse);

        values[BackupKeyStore.legacyStorageKey] = 'stale';
        await store.delete();
        expect(values, isEmpty);
      },
    );

    test('a failed write is reported as unavailable', () async {
      final storage = MockSecureStorage();
      when(
        () => storage.read(key: any(named: 'key')),
      ).thenAnswer((_) async => null);
      when(
        () => storage.write(
          key: any(named: 'key'),
          value: any(named: 'value'),
        ),
      ).thenThrow(PlatformException(code: 'keychain'));

      final store = BackupKeyStore(storage: storage);
      await expectLater(
        store.write(
          BackupKeyMaterial(
            dataKey: Uint8List(32),
            wrappedKeys: const [],
            wrapRevision: 0,
          ),
        ),
        throwsA(isA<KeyUnavailableException>()),
      );
    });
  });
}
