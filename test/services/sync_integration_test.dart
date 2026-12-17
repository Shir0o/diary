import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:diary/data/diary_entry_store.dart';
import 'package:diary/data/in_memory_diary_entry_store.dart';
import 'package:diary/data/purged_entry_log.dart';
import 'package:diary/data/sqlite_diary_entry_store.dart';
import 'package:diary/models/diary_entry.dart';
import 'package:diary/services/backup_codec.dart';
import 'package:diary/services/drive_service.dart';
import 'package:diary/services/encryption_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../helpers/fake_drive.dart';

class MockGoogleSignIn extends Mock implements GoogleSignIn {}

class MockAccount extends Mock implements GoogleSignInAccount {}

class MockAuthorizationClient extends Mock
    implements GoogleSignInAuthorizationClient {}

const fastKdf = KdfParams(memoryKib: KdfParams.minMemoryKib, iterations: 1);
const passphrase = 'correct horse battery';

DiaryEntry entry(
  String id, {
  bool isDeleted = false,
  DateTime? updatedAt,
  String? content,
}) => DiaryEntry(
  id: id,
  date: DateTime(2026, 5, 1, 9),
  title: 'Entry $id',
  content: content ?? 'Content $id',
  mood: '📝',
  isDeleted: isDeleted,
  updatedAt: updatedAt ?? DateTime.utc(2026, 5, 1, 9),
);

void main() {
  late NewBackupKey key;
  late NewBackupKey otherKey;
  late FakeDrive fake;
  final signIn = MockGoogleSignIn();

  setUpAll(() async {
    registerFallbackValue(<String>[]);
    key = await BackupCodec.createKey(passphrase, params: fastKdf);
    otherKey = await BackupCodec.createKey(passphrase, params: fastKdf);
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    fake = FakeDrive();
  });

  DriveService device({
    String prefix = '',
    InMemoryBackupKeyStore? keys,
    String? deviceKey,
    LegacyDatabaseReader? legacyDatabaseReader,
  }) => DriveService(
    signIn,
    testClient: fake.client,
    preferencePrefix: prefix,
    encryptionKey: deviceKey,
    backupKeyStore: keys ?? InMemoryBackupKeyStore(key.material),
    legacyDatabaseReader: legacyDatabaseReader,
  );

  FakeDriveFile backup() => fake.single(DriveService.backupFileName)!;

  Set<String> remoteIds([BackupKeyMaterial? material]) =>
      DiaryEntryStore.fromJSONL(
        BackupCodec.decode(material ?? key.material, backup().bytes),
      ).map((e) => e.id).toSet();

  Future<Set<String>> localIds(DiaryEntryStore store) async =>
      (await store.loadEntries()).map((e) => e.id).toSet();

  group('v2 backup', () {
    test('lives in appDataFolder, encrypted, in the v2 format', () async {
      final store = InMemoryDiaryEntryStore([
        entry('secret', content: 'Secret content'),
      ]);

      await device().sync(store);

      final file = backup();
      expect(file.space, 'appDataFolder');
      expect(file.bytes.sublist(0, 8), utf8.encode('DIARYBAK'));
      expect(latin1.decode(file.bytes), isNot(contains('Secret content')));
      expect(remoteIds(), {'secret'});
      expect(
        fake.requests.where((r) => r.startsWith('GET /drive/v3/files ')),
        everyElement(
          anyOf(contains('spaces=appDataFolder'), contains('spaces=drive')),
        ),
      );
      expect(
        fake.requests.where(
          (r) => r.contains(DriveService.backupFileName) && r.startsWith('GET'),
        ),
        everyElement(contains('spaces=appDataFolder')),
      );
    });

    test('interleaved writes on two devices with one key converge', () async {
      final storeA = InMemoryDiaryEntryStore();
      final storeB = InMemoryDiaryEntryStore();
      final serviceA = device(prefix: 'a_');
      final serviceB = device(prefix: 'b_');

      final entry1 = entry('1', updatedAt: DateTime.now().toUtc());
      await storeA.upsertEntry(entry1);
      expect((await serviceA.sync(storeA)).outcome, SyncOutcome.uploaded);

      await serviceB.sync(storeB);
      expect(await localIds(storeB), {'1'});

      await Future.delayed(const Duration(milliseconds: 2));
      await storeB.upsertEntry(entry('2', updatedAt: DateTime.now().toUtc()));
      await storeA.upsertEntry(
        entry1.copyWith(title: 'Edited', updatedAt: DateTime.now().toUtc()),
      );
      await serviceB.sync(storeB);
      await serviceA.sync(storeA);
      await serviceB.sync(storeB);

      for (final store in [storeA, storeB]) {
        final entries = await store.loadEntries();
        expect(entries.map((e) => e.id).toSet(), {'1', '2'});
        expect(entries.firstWhere((e) => e.id == '1').title, 'Edited');
      }
      expect(fake.named(DriveService.backupFileName), hasLength(1));
    });

    test('an unchanged remote with no local changes is left alone', () async {
      final store = InMemoryDiaryEntryStore([entry('1')]);
      final service = device();
      await service.sync(store);
      final version = backup().version;

      final result = await service.sync(store);

      expect(result.outcome, SyncOutcome.alreadyInSync);
      expect(backup().version, version);
    });

    test('a 412 conflict is retried', () async {
      final store = InMemoryDiaryEntryStore([entry('1')]);
      final service = device();
      await service.sync(store);
      await Future.delayed(const Duration(milliseconds: 2));
      await store.upsertEntry(
        entry('1', updatedAt: DateTime.now().toUtc(), content: 'new'),
      );

      fake.fail412Count = 1;
      final result = await service.sync(store);

      expect(result.outcome, SyncOutcome.uploaded);
      expect(fake.fail412Count, 0);
    });

    test('a Drive checksum mismatch fails the sync', () async {
      fake.wrongMd5 = true;
      await expectLater(
        device().sync(InMemoryDiaryEntryStore([entry('1')])),
        throwsA(isA<BackupVerificationException>()),
      );
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('v2_last_remote_version'), isNull);
    });
  });

  group('never overwrites what it cannot read', () {
    test('without a backup key nothing is sent at all', () async {
      final service = device(keys: InMemoryBackupKeyStore());

      await expectLater(
        service.sync(InMemoryDiaryEntryStore([entry('1')])),
        throwsA(isA<BackupSetupRequiredException>()),
      );
      expect(fake.requests, isEmpty);
    });

    test('a backup made with another key is not overwritten', () async {
      final theirs = fake.add(
        DriveService.backupFileName,
        BackupCodec.encode(otherKey.material, ''),
        space: 'appDataFolder',
      );
      final before = Uint8List.fromList(theirs.bytes);
      final store = InMemoryDiaryEntryStore([entry('1')]);

      await expectLater(
        device().sync(store),
        throwsA(isA<BackupKeyMismatchException>()),
      );
      expect(theirs.bytes, before);
      expect(theirs.version, 1);
      expect(await localIds(store), {'1'});
    });

    test('a damaged backup is not overwritten', () async {
      final bytes = BackupCodec.encode(key.material, 'x');
      bytes[bytes.length - 1] ^= 1;
      final file = fake.add(
        DriveService.backupFileName,
        bytes,
        space: 'appDataFolder',
      );

      await expectLater(
        device().sync(InMemoryDiaryEntryStore([entry('1')])),
        throwsA(isA<CorruptBackupException>()),
      );
      expect(file.version, 1);
    });

    test('a newer format means no upload', () async {
      final bytes = BackupCodec.encode(key.material, '')..[8] = 3;
      final file = fake.add(
        DriveService.backupFileName,
        bytes,
        space: 'appDataFolder',
      );

      await expectLater(
        device().sync(InMemoryDiaryEntryStore([entry('1')])),
        throwsA(isA<UnsupportedBackupFormatException>()),
      );
      expect(file.version, 1);
      expect(fake.requests.where((r) => r.startsWith('PATCH')), isEmpty);
    });
  });

  group('restore and keys', () {
    test('a new device unlocks with the passphrase, then restores', () async {
      await device().sync(InMemoryDiaryEntryStore([entry('1'), entry('2')]));

      final keys = InMemoryBackupKeyStore();
      final newPhone = device(prefix: 'new_', keys: keys);
      final store = InMemoryDiaryEntryStore();
      await expectLater(
        newPhone.sync(store),
        throwsA(isA<BackupSetupRequiredException>()),
      );

      final backup = (await newPhone.fetchRemoteBackup())!;
      await expectLater(
        BackupCodec.unlockAndVerify(backup, 'wrong passphrase!'),
        throwsA(isA<WrongPassphraseException>()),
      );
      expect(keys.material, isNull);
      await keys.write(await BackupCodec.unlockAndVerify(backup, passphrase));
      await newPhone.sync(store);

      expect(await localIds(store), {'1', '2'});
    });

    test('the recovery code restores too', () async {
      await device().sync(InMemoryDiaryEntryStore([entry('1')]));
      final keys = InMemoryBackupKeyStore();
      final newPhone = device(prefix: 'new_', keys: keys);

      final backup = (await newPhone.fetchRemoteBackup())!;
      await keys.write(
        await BackupCodec.unlockAndVerify(
          backup,
          key.recoveryCode,
          recoveryCode: true,
        ),
      );
      final store = InMemoryDiaryEntryStore();
      await newPhone.sync(store);

      expect(await localIds(store), {'1'});
    });

    test('a passphrase change reaches the other devices', () async {
      final keysA = InMemoryBackupKeyStore(key.material);
      final keysB = InMemoryBackupKeyStore(key.material);
      final storeA = InMemoryDiaryEntryStore([entry('1')]);
      final storeB = InMemoryDiaryEntryStore();
      await device(prefix: 'a_', keys: keysA).sync(storeA);
      await device(prefix: 'b_', keys: keysB).sync(storeB);

      await keysA.write(
        await BackupCodec.changePassphrase(
          key.material,
          'a brand new passphrase',
          params: fastKdf,
        ),
      );
      await storeA.upsertEntry(entry('2', updatedAt: DateTime.now().toUtc()));
      await device(prefix: 'a_', keys: keysA).sync(storeA);
      await device(prefix: 'b_', keys: keysB).sync(storeB);

      expect(keysB.material!.wrapRevision, 1);
      // B's later uploads keep the new passphrase.
      await storeB.upsertEntry(entry('3', updatedAt: DateTime.now().toUtc()));
      await device(prefix: 'b_', keys: keysB).sync(storeB);
      final header = BackupCodec.readHeader(backup().bytes);
      await expectLater(
        BackupCodec.unlockWithPassphrase(header, passphrase),
        throwsA(isA<WrongPassphraseException>()),
      );
      await BackupCodec.unlockWithPassphrase(header, 'a brand new passphrase');
    });

    test('rotating the key re-uploads and the other device unlocks', () async {
      final keysA = InMemoryBackupKeyStore(key.material);
      final keysB = InMemoryBackupKeyStore(key.material);
      final storeA = InMemoryDiaryEntryStore([entry('1')]);
      final storeB = InMemoryDiaryEntryStore();
      final serviceA = device(prefix: 'a_', keys: keysA);
      final serviceB = device(prefix: 'b_', keys: keysB);
      await serviceA.sync(storeA);
      await serviceB.sync(storeB);
      await storeB.upsertEntry(
        entry('b-only', updatedAt: DateTime.now().toUtc()),
      );
      await serviceB.sync(storeB);

      final rotated = await BackupCodec.rotateKey(
        keysA.material!,
        'a rotated passphrase',
        params: fastKdf,
      );
      await storeA.upsertEntry(entry('2', updatedAt: DateTime.now().toUtc()));
      await serviceA.rotateBackupKey(storeA, rotated.material);

      expect(keysA.material!.keyId, rotated.material.keyId);
      final header = BackupCodec.readHeader(backup().bytes);
      expect(header.keyId, rotated.material.keyId);
      await expectLater(
        BackupCodec.unlockWithPassphrase(header, passphrase),
        throwsA(isA<WrongPassphraseException>()),
      );
      // The rotation merged the old-key remote entries before uploading.
      expect(await localIds(storeA), {'1', '2', 'b-only'});

      // B still holds the old key and must unlock the new backup.
      await expectLater(
        serviceB.sync(storeB),
        throwsA(isA<BackupKeyMismatchException>()),
      );
      final downloaded = (await serviceB.fetchRemoteBackup())!;
      await keysB.write(
        await BackupCodec.unlockAndVerify(downloaded, 'a rotated passphrase'),
      );
      await serviceB.sync(storeB);
      expect(await localIds(storeB), {'1', '2', 'b-only'});

      // B's later uploads keep the new key, passphrase and recovery code.
      await storeB.upsertEntry(entry('3', updatedAt: DateTime.now().toUtc()));
      await serviceB.sync(storeB);
      final latest = BackupCodec.readHeader(backup().bytes);
      expect(latest.keyId, rotated.material.keyId);
      expect(
        (await BackupCodec.unlockWithPassphrase(
          latest,
          'a rotated passphrase',
        )).keyId,
        rotated.material.keyId,
      );
      expect(
        (await BackupCodec.unlockWithRecoveryCode(
          latest,
          rotated.recoveryCode,
        )).keyId,
        rotated.material.keyId,
      );

      // A third device can also unlock the rotated backup with its recovery
      // code.
      final keysC = InMemoryBackupKeyStore(key.material);
      final storeC = InMemoryDiaryEntryStore();
      final serviceC = device(prefix: 'c_', keys: keysC);
      await expectLater(
        serviceC.sync(storeC),
        throwsA(isA<BackupKeyMismatchException>()),
      );
      final forC = (await serviceC.fetchRemoteBackup())!;
      await keysC.write(
        await BackupCodec.unlockAndVerify(
          forC,
          rotated.recoveryCode,
          recoveryCode: true,
        ),
      );
      await serviceC.sync(storeC);
      expect(await localIds(storeC), {'1', '2', 'b-only', '3'});
    });

    test('a passphrase change alone is uploaded', () async {
      final keys = InMemoryBackupKeyStore(key.material);
      final store = InMemoryDiaryEntryStore([entry('1')]);
      final service = device(keys: keys);
      await service.sync(store);

      // No entry changes at all, only the passphrase.
      await keys.write(
        await BackupCodec.changePassphrase(
          key.material,
          'a brand new passphrase',
          params: fastKdf,
        ),
      );
      expect((await service.sync(store)).outcome, SyncOutcome.uploaded);

      final header = BackupCodec.readHeader(backup().bytes);
      await expectLater(
        BackupCodec.unlockWithPassphrase(header, passphrase),
        throwsA(isA<WrongPassphraseException>()),
      );
      await BackupCodec.unlockWithPassphrase(header, 'a brand new passphrase');
      expect((await service.sync(store)).outcome, SyncOutcome.alreadyInSync);
    });

    test('simultaneous passphrase changes settle on one result', () async {
      final keysA = InMemoryBackupKeyStore(key.material);
      final keysB = InMemoryBackupKeyStore(key.material);
      final storeA = InMemoryDiaryEntryStore([entry('1')]);
      final storeB = InMemoryDiaryEntryStore();
      final serviceA = device(prefix: 'a_', keys: keysA);
      final serviceB = device(prefix: 'b_', keys: keysB);
      await serviceA.sync(storeA);
      await serviceB.sync(storeB);

      for (final (keys, newPassphrase) in [
        (keysA, 'passphrase from phone A'),
        (keysB, 'passphrase from phone B'),
      ]) {
        await keys.write(
          await BackupCodec.changePassphrase(
            key.material,
            newPassphrase,
            params: fastKdf,
          ),
        );
      }
      for (var i = 0; i < 2; i++) {
        await serviceA.sync(storeA);
        await serviceB.sync(storeB);
      }

      expect(keysA.material!.wrapDigest, keysB.material!.wrapDigest);
      expect(
        BackupCodec.readHeader(backup().bytes).wrapDigest,
        keysA.material!.wrapDigest,
      );
    });

    test(
      'a duplicate this device created with an old key is removed',
      () async {
        // Phone B sets up its own backup at the same moment as phone A...
        final keysB = InMemoryBackupKeyStore(otherKey.material);
        final storeB = InMemoryDiaryEntryStore([entry('from-b')]);
        final serviceB = device(prefix: 'b_', keys: keysB);
        await serviceB.sync(storeB);
        final orphan = backup();
        // ...but A's file is older, so everyone uses A's.
        final ofA = fake.add(
          DriveService.backupFileName,
          BackupCodec.encode(
            key.material,
            DiaryEntryStore.toJSONL([entry('a')]),
          ),
          space: 'appDataFolder',
          createdTime: DateTime.utc(2025),
        );
        // A file another device made is never touched.
        final foreign = fake.add(
          DriveService.backupFileName,
          BackupCodec.encode(otherKey.material, ''),
          space: 'appDataFolder',
        );

        await expectLater(
          serviceB.sync(storeB),
          throwsA(isA<BackupKeyMismatchException>()),
        );
        await keysB.write(key.material);
        await serviceB.sync(storeB);

        expect(fake.files[orphan.id], isNull);
        expect(fake.files[foreign.id], isNotNull);
        expect(
          DiaryEntryStore.fromJSONL(
            BackupCodec.decode(key.material, fake.files[ofA.id]!.bytes),
          ).map((e) => e.id).toSet(),
          {'a', 'from-b'},
        );
      },
    );

    test('replace merges a backup this device can read', () async {
      await device().sync(InMemoryDiaryEntryStore([entry('remote-only')]));
      final store = InMemoryDiaryEntryStore([entry('mine')]);

      await device(prefix: 'other_').replaceCloudBackup(store);

      expect(remoteIds(), {'remote-only', 'mine'});
      expect(await localIds(store), {'remote-only', 'mine'});
    });

    test('replace refuses a backup from a newer app version', () async {
      final bytes = BackupCodec.encode(otherKey.material, '')..[8] = 3;
      final file = fake.add(
        DriveService.backupFileName,
        bytes,
        space: 'appDataFolder',
      );

      await expectLater(
        device().replaceCloudBackup(InMemoryDiaryEntryStore([entry('1')])),
        throwsA(isA<UnsupportedBackupFormatException>()),
      );
      expect(file.version, 1);
    });

    test('clearLocalBackupState keeps the cloud copy', () async {
      final keys = InMemoryBackupKeyStore(key.material);
      final service = device(keys: keys);
      await service.sync(InMemoryDiaryEntryStore([entry('1')]));

      await service.clearLocalBackupState();

      expect(keys.material, isNull);
      expect(fake.named(DriveService.backupFileName), hasLength(1));
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getKeys().where((k) => k.startsWith('v2_')), isEmpty);
    });

    test('replace overwrites an unreadable backup in place', () async {
      final theirs = fake.add(
        DriveService.backupFileName,
        BackupCodec.encode(
          otherKey.material,
          DiaryEntryStore.toJSONL([entry('lost')]),
        ),
        space: 'appDataFolder',
      );
      final store = InMemoryDiaryEntryStore([entry('mine')]);
      final service = device();

      await service.replaceCloudBackup(store);

      expect(fake.named(DriveService.backupFileName).single.id, theirs.id);
      expect(remoteIds(), {'mine'});
      expect(await localIds(store), {'mine'});
      expect((await service.sync(store)).outcome, SyncOutcome.alreadyInSync);
    });

    test(
      'deleteRemoteBackup removes every backup, the state and the key',
      () async {
        final keys = InMemoryBackupKeyStore(key.material);
        final service = device(keys: keys);
        await service.sync(InMemoryDiaryEntryStore([entry('1')]));
        fake.add('diary.jsonl', utf8.encode('x'));

        await service.deleteRemoteBackup();

        expect(fake.files, isEmpty);
        expect(keys.material, isNull);
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getKeys().where((k) => k.contains('remote')), isEmpty);
        expect(prefs.getBool(DriveService.legacyCleanupDoneKey), isNull);
      },
    );
  });

  group('migration of the visible v0.5.0 backups', () {
    final deviceKey = base64Encode(List<int>.generate(32, (i) => i));
    final foreignKey = base64Encode(List<int>.filled(32, 7));

    Future<bool> cleanupDone() async =>
        (await SharedPreferences.getInstance()).getBool(
          DriveService.legacyCleanupDoneKey,
        ) ??
        false;

    test('plaintext, same-key v1 and .db backups merge, then go', () async {
      fake.add(
        DriveService.legacyBackupFileName,
        utf8.encode(DiaryEntryStore.toJSONL([entry('plain')])),
      );
      fake.add(
        DriveService.legacyBackupFileName,
        utf8.encode(
          BackupCipher(
            deviceKey,
          ).encrypt(DiaryEntryStore.toJSONL([entry('v1')])),
        ),
      );
      fake.add(DriveService.legacyDatabaseFileName, [1, 2, 3]);
      final store = InMemoryDiaryEntryStore([entry('local')]);

      await device(
        deviceKey: deviceKey,
        legacyDatabaseReader: (bytes, _) async {
          expect(bytes, [1, 2, 3]);
          return [entry('db')];
        },
      ).sync(store);

      expect(remoteIds(), {'local', 'plain', 'v1', 'db'});
      expect(await localIds(store), {'local', 'plain', 'v1', 'db'});
      expect(fake.named(DriveService.legacyBackupFileName), isEmpty);
      expect(fake.named(DriveService.legacyDatabaseFileName), isEmpty);
      expect(await cleanupDone(), isTrue);
    });

    test(
      'a v1 backup from another key is kept, never read as plaintext',
      () async {
        final foreign = fake.add(
          DriveService.legacyBackupFileName,
          utf8.encode(
            BackupCipher(
              foreignKey,
            ).encrypt(DiaryEntryStore.toJSONL([entry('theirs')])),
          ),
        );
        final store = InMemoryDiaryEntryStore([entry('mine')]);
        final service = device(deviceKey: deviceKey);

        await service.sync(store);

        expect(fake.files[foreign.id], isNotNull);
        expect(remoteIds(), {'mine'});
        expect(await cleanupDone(), isTrue);
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getBool(DriveService.legacyForeignKeptKey), isTrue);

        // Replace cloud backup clears it, after the new backup is verified.
        await service.replaceCloudBackup(store);
        expect(fake.files[foreign.id], isNull);
        expect(prefs.getBool(DriveService.legacyForeignKeptKey), isFalse);
      },
    );

    test(
      'a real legacy .db is read through a temp file, then removed',
      () async {
        final tempDir = await Directory.systemTemp.createTemp('legacy_sync');
        addTearDown(() => tempDir.delete(recursive: true));
        sqfliteFfiInit();
        final legacyStore = SqliteDiaryEntryStore(
          databaseFactory: databaseFactoryFfi,
          databasePath: '${tempDir.path}/legacy.db',
        );
        await legacyStore.saveEntries([entry('legacy-db')]);
        await legacyStore.close();
        final legacy = fake.add(
          DriveService.legacyDatabaseFileName,
          await File('${tempDir.path}/legacy.db').readAsBytes(),
        );
        final store = SqliteDiaryEntryStore(
          databaseFactory: databaseFactoryFfi,
          databasePath: inMemoryDatabasePath,
        );
        addTearDown(store.close);

        await DriveService(
          signIn,
          testClient: fake.client,
          backupKeyStore: InMemoryBackupKeyStore(key.material),
          tempDatabaseDirectory: () async => tempDir.path,
        ).sync(store);

        expect(await localIds(store), {'legacy-db'});
        expect(remoteIds(), {'legacy-db'});
        expect(fake.files[legacy.id], isNull);
        expect(File('${tempDir.path}/temp_import.db').existsSync(), isFalse);
      },
    );

    test(
      'an unreadable legacy .db is kept and its temp file removed',
      () async {
        final tempDir = await Directory.systemTemp.createTemp('legacy_bad');
        addTearDown(() => tempDir.delete(recursive: true));
        sqfliteFfiInit();
        final legacy = fake.add(
          DriveService.legacyDatabaseFileName,
          utf8.encode('not a sqlite database'),
        );
        final store = SqliteDiaryEntryStore(
          databaseFactory: databaseFactoryFfi,
          databasePath: inMemoryDatabasePath,
        );
        addTearDown(store.close);

        await DriveService(
          signIn,
          testClient: fake.client,
          backupKeyStore: InMemoryBackupKeyStore(key.material),
          tempDatabaseDirectory: () async => tempDir.path,
        ).sync(store);

        expect(fake.files[legacy.id], isNotNull);
        expect(File('${tempDir.path}/temp_import.db').existsSync(), isFalse);
      },
    );

    test('a damaged v1 envelope is kept, not parsed as plaintext', () async {
      final damaged = fake.add(
        DriveService.legacyBackupFileName,
        utf8.encode('${BackupCipher.envelopePrefix}{not json'),
      );

      await device(deviceKey: deviceKey).sync(InMemoryDiaryEntryStore());

      expect(fake.files[damaged.id], isNotNull);
      expect(remoteIds(), isEmpty);
    });

    test('a failed verification keeps the old backup', () async {
      final legacy = fake.add(
        DriveService.legacyBackupFileName,
        utf8.encode(DiaryEntryStore.toJSONL([entry('plain')])),
      );
      var downloads = 0;
      fake.onDownload = (file, bytes) {
        if (file.name != DriveService.backupFileName) return bytes;
        // The re-download after upload comes back without the legacy entry.
        downloads++;
        return BackupCodec.encode(key.material, '');
      };

      await expectLater(
        device().sync(InMemoryDiaryEntryStore()),
        throwsA(isA<BackupVerificationException>()),
      );
      expect(downloads, 1);
      expect(fake.files[legacy.id], isNotNull);
      expect(await cleanupDone(), isFalse);
    });

    test(
      'an interrupted run finishes on the next sync, no duplicates',
      () async {
        final legacy = fake.add(
          DriveService.legacyBackupFileName,
          utf8.encode(DiaryEntryStore.toJSONL([entry('plain')])),
        );
        final store = InMemoryDiaryEntryStore([entry('local')]);
        final service = device();

        // Killed after the v2 upload, before the old file was checked.
        fake.onDownload = (file, bytes) =>
            file.name == DriveService.backupFileName
            ? throw const SocketException('connection lost')
            : bytes;
        await expectLater(service.sync(store), throwsA(anything));
        expect(fake.files[legacy.id], isNotNull);
        expect(await cleanupDone(), isFalse);

        // The delete then fails once.
        fake.onDownload = null;
        fake.failDeleteCount = 1;
        await service.sync(store);
        expect(fake.files[legacy.id], isNotNull);
        expect(await cleanupDone(), isFalse);

        await service.sync(store);
        expect(fake.files[legacy.id], isNull);
        expect(await cleanupDone(), isTrue);
        expect(fake.named(DriveService.backupFileName), hasLength(1));
        final entries = DiaryEntryStore.fromJSONL(
          BackupCodec.decode(key.material, backup().bytes),
        );
        expect(entries.map((e) => e.id).toList()..sort(), ['local', 'plain']);
        expect((await store.loadEntries()), hasLength(2));
      },
    );
  });

  group('local count guard', () {
    test(
      'a shrunken local set is merged, not uploaded over the backup',
      () async {
        final service = device();
        await service.sync(
          InMemoryDiaryEntryStore([entry('1'), entry('2'), entry('3')]),
        );
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getInt('v2_last_remote_count'), 3);

        final emptied = InMemoryDiaryEntryStore();
        await emptied.upsertEntry(
          entry('new').copyWith(updatedAt: DateTime.now().toUtc()),
        );
        await service.sync(emptied);

        expect(remoteIds(), {'1', '2', '3', 'new'});
        expect(await localIds(emptied), {'1', '2', '3', 'new'});
        expect(prefs.getInt('v2_last_remote_count'), 4);
      },
    );

    test('a shrunken local set without local changes is restored', () async {
      final service = device();
      await service.sync(InMemoryDiaryEntryStore([entry('1'), entry('2')]));

      final emptied = InMemoryDiaryEntryStore();
      await service.sync(emptied);

      expect(await localIds(emptied), {'1', '2'});
    });

    test('entries emptied from the trash stay deleted', () async {
      final store = InMemoryDiaryEntryStore([
        entry('kept'),
        entry('trashed', isDeleted: true),
      ]);
      final service = device();
      await service.sync(store);

      await store.permanentlyDeleteEntries(['trashed']);
      await service.sync(store);

      expect(await localIds(store), {'kept'});
      expect(remoteIds(), {'kept'});
    });

    test('trashed and purged with no sync in between stays gone', () async {
      final store = InMemoryDiaryEntryStore([entry('kept'), entry('gone')]);
      final service = device();
      await service.sync(store);

      await store.trashEntry('gone', true);
      await store.permanentlyDeleteEntry('gone');
      final prefs = await SharedPreferences.getInstance();
      expect(PurgedEntryLog.load(prefs), {'gone'});

      await service.sync(store);

      expect(await localIds(store), {'kept'});
      expect(remoteIds(), {'kept'});
      expect(PurgedEntryLog.load(prefs), isEmpty);
    });
  });

  group('Drive authorization', () {
    late MockAccount account;
    late MockAuthorizationClient authorization;

    setUp(() {
      account = MockAccount();
      authorization = MockAuthorizationClient();
      when(() => account.authorizationClient).thenReturn(authorization);
      when(
        () => authorization.authorizationForScopes(any()),
      ).thenAnswer((_) async => null);
      when(() => authorization.authorizeScopes(any())).thenAnswer(
        (_) async =>
            const GoogleSignInClientAuthorization(accessToken: 'token'),
      );
    });

    DriveService signedIn() => DriveService(
      signIn,
      currentUserProvider: () => account,
      backupKeyStore: InMemoryBackupKeyStore(key.material),
    );

    test('auto-sync without the app-data grant never prompts', () async {
      await expectLater(
        signedIn().sync(InMemoryDiaryEntryStore()),
        throwsA(isA<DriveAuthorizationRequiredException>()),
      );
      verify(
        () => authorization.authorizationForScopes(DriveService.backupScopes),
      ).called(1);
      verifyNever(() => authorization.authorizeScopes(any()));
    });

    test('a tap prompts, then checks the backup scope was granted', () async {
      await expectLater(
        signedIn().sync(InMemoryDiaryEntryStore(), interactive: true),
        throwsA(isA<DriveAuthorizationRequiredException>()),
      );
      // Old backups may remain, so drive.file is asked for too.
      verify(
        () => authorization.authorizeScopes(DriveService.legacyScopes),
      ).called(1);
      verify(
        () => authorization.authorizationForScopes(DriveService.backupScopes),
      ).called(2);
    });

    test('without drive.file the backup syncs and old files wait', () async {
      when(
        () => authorization.authorizationForScopes(DriveService.backupScopes),
      ).thenAnswer(
        (_) async => const GoogleSignInClientAuthorization(accessToken: 't'),
      );
      final legacy = fake.add(
        DriveService.legacyBackupFileName,
        utf8.encode(DiaryEntryStore.toJSONL([entry('old')])),
      );
      final store = InMemoryDiaryEntryStore([entry('1')]);
      final service = DriveService(
        signIn,
        currentUserProvider: () => account,
        backupKeyStore: InMemoryBackupKeyStore(key.material),
        clientFactory: (_, scopes) {
          expect(scopes, DriveService.backupScopes);
          return fake.client;
        },
      );

      await service.sync(store);

      expect(remoteIds(), {'1'});
      expect(fake.files[legacy.id], isNotNull);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(DriveService.legacyCleanupDoneKey), isNull);
      verifyNever(() => authorization.authorizeScopes(any()));
    });

    test('a tap during auto-sync still asks for permission', () async {
      final service = signedIn();
      final store = InMemoryDiaryEntryStore();
      final auto = service.sync(store);
      final tap = service.sync(store, interactive: true);
      await expectLater(auto, throwsA(anything));
      await expectLater(tap, throwsA(anything));
      verify(() => authorization.authorizeScopes(any())).called(1);
    });

    test('only drive.appdata is required', () {
      expect(DriveService.backupScopes, [
        'https://www.googleapis.com/auth/drive.appdata',
      ]);
      expect(
        DriveService.legacyScopes,
        contains('https://www.googleapis.com/auth/drive.file'),
      );
    });
  });

  test('sync errors map to messages without secrets', () {
    expect(
      describeSyncError(const BackupKeyMismatchException()),
      contains('different passphrase'),
    );
    expect(
      describeSyncError(const CorruptBackupException('x')),
      contains('nothing was overwritten'),
    );
    expect(describeSyncError(Exception('net')), startsWith('Sync failed:'));
  });
}
