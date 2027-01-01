import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:diary/data/diary_entry_store.dart';
import 'package:diary/data/in_memory_diary_entry_store.dart';
import 'package:diary/models/diary_entry.dart';
import 'package:diary/services/attachment_vault.dart';
import 'package:diary/services/backup_codec.dart';
import 'package:diary/services/data_rights_service.dart';
import 'package:diary/services/drive_service.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/fake_drive.dart';

class MockDriveService extends Mock implements DriveService {}

void main() {
  late Directory tempDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    AttachmentVault.configuredKey = base64.encode(
      List<int>.generate(32, (i) => i + 1),
    );
    tempDir = await Directory.systemTemp.createTemp('diary_export_test');
  });

  tearDown(() async {
    AttachmentVault.configuredKey = null;
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  test(
    'exportEntries writes complete JSONL including trashed entries',
    () async {
      final store = InMemoryDiaryEntryStore([
        DiaryEntry(
          id: 'active',
          date: DateTime(2026, 5, 1, 9),
          title: 'Active',
          content: 'Active content',
          mood: '😊',
          tags: const ['work'],
        ),
        DiaryEntry(
          id: 'trashed',
          date: DateTime(2026, 4, 1, 9),
          title: 'Trashed',
          content: 'Trashed content',
          mood: '😢',
          isDeleted: true,
        ),
      ]);
      File? shared;
      final service = DataRightsService(
        exportDirectory: () async => tempDir,
        shareFile: (file) async => shared = file,
      );

      final file = await service.exportEntries(store);
      final bytes = await file.readAsBytes();
      expect(file.existsSync(), isTrue);
      expect(file.path, endsWith('.zip'));
      final archive = ZipDecoder().decodeBytes(bytes);
      final exportEntry = archive.find('diary_export.jsonl');
      expect(exportEntry, isNotNull);
      final exported = DiaryEntryStore.fromJSONL(
        utf8.decode(exportEntry!.content as List<int>),
      );
      expect(exported.map((e) => e.id), containsAll(['active', 'trashed']));

      await service.shareFile(file);

      expect(shared, file);
      expect(file.existsSync(), isFalse);
    },
  );

  test('exportEntries includes local image attachments', () async {
    final image = File('${tempDir.path}/photo.jpg');
    await image.writeAsBytes([1, 2, 3]);
    final store = InMemoryDiaryEntryStore([
      DiaryEntry(
        id: 'with-image',
        date: DateTime(2026, 5, 1, 9),
        title: 'With image',
        content: 'Content',
        mood: '😊',
        imageUrls: [image.path, 'https://example.com/remote.jpg'],
      ),
    ]);
    final service = DataRightsService(exportDirectory: () async => tempDir);

    final file = await service.exportEntries(store);

    final archive = ZipDecoder().decodeBytes(await file.readAsBytes());
    final imageNames = archive.files
        .map((entry) => entry.name)
        .where((name) => name.startsWith('images/'));
    expect(imageNames, ['images/0_photo.jpg']);
    expect(archive.find('images/0_photo.jpg')!.content, [1, 2, 3]);
  });

  test('voice recordings are exported, and deleted with all data', () async {
    final recording = File('${tempDir.path}/voice.m4a');
    await recording.writeAsBytes([4, 5, 6]);
    final store = InMemoryDiaryEntryStore([
      DiaryEntry(
        id: 'with-recording',
        date: DateTime(2026, 5, 1, 9),
        title: 'With recording',
        content: '',
        mood: '😊',
        recordings: [
          VoiceRecording(path: recording.path, seconds: 1),
          VoiceRecording(path: '${tempDir.path}/missing.m4a', seconds: 1),
        ],
      ),
    ]);
    final service = DataRightsService(
      exportDirectory: () async => tempDir,
      documentsDirectory: () async => tempDir,
    );

    final file = await service.exportEntries(store);
    final archive = ZipDecoder().decodeBytes(await file.readAsBytes());
    final names = archive.files
        .map((entry) => entry.name)
        .where((name) => name.startsWith('recordings/'));
    expect(names, ['recordings/0_voice.m4a']);
    expect(archive.find('recordings/0_voice.m4a')!.content, [4, 5, 6]);

    await service.deleteAllData(store: store);
    expect(recording.existsSync(), isFalse);
  });

  test(
    'exportEntries decrypts encrypted images and recordings into the ZIP',
    () async {
      final image = File('${tempDir.path}/photo.jpg');
      final recording = File('${tempDir.path}/voice.m4a');
      await AttachmentVault.shared.writeEncrypted(image.path, [1, 2, 3]);
      await AttachmentVault.shared.writeEncrypted(recording.path, [4, 5, 6]);
      final store = InMemoryDiaryEntryStore([
        DiaryEntry(
          id: 'encrypted',
          date: DateTime(2026, 5, 1, 9),
          title: 'Encrypted',
          content: '',
          mood: '😊',
          imageUrls: [image.path],
          recordings: [VoiceRecording(path: recording.path, seconds: 1)],
        ),
      ]);
      final service = DataRightsService(
        exportDirectory: () async => tempDir,
        documentsDirectory: () async => tempDir,
      );

      final file = await service.exportEntries(store);
      final archive = ZipDecoder().decodeBytes(await file.readAsBytes());

      expect(archive.find('images/0_photo.jpg')!.content, [1, 2, 3]);
      expect(archive.find('recordings/0_voice.m4a')!.content, [4, 5, 6]);
      expect(await AttachmentVault.shared.isEncryptedFile(image.path), isTrue);
      expect(
        await AttachmentVault.shared.isEncryptedFile(recording.path),
        isTrue,
      );
    },
  );

  test(
    'deleteAllData deletes local data without touching remote when asked',
    () async {
      final image = File('${tempDir.path}/photo.jpg');
      await image.writeAsBytes([1, 2, 3]);
      final store = InMemoryDiaryEntryStore([
        DiaryEntry(
          id: 'entry-1',
          date: DateTime(2026, 5, 1, 9),
          title: 'Entry',
          content: 'Content',
          mood: '😊',
          imageUrls: [image.path],
        ),
      ]);
      final drive = MockDriveService();

      final service = DataRightsService(exportDirectory: () async => tempDir);
      await service.deleteAllData(
        store: store,
        driveService: drive,
        deleteRemote: false,
      );

      expect(await store.loadEntries(), isEmpty);
      expect(image.existsSync(), isFalse);
      verifyNever(() => drive.deleteRemoteBackup());
    },
  );

  test(
    'deleteAllData clears entries, local images, and remote backup',
    () async {
      final image = File('${tempDir.path}/photo.jpg');
      await image.writeAsBytes([1, 2, 3]);
      final store = InMemoryDiaryEntryStore([
        DiaryEntry(
          id: 'entry-1',
          date: DateTime(2026, 5, 1, 9),
          title: 'Entry',
          content: 'Content',
          mood: '😊',
          imageUrls: [image.path, 'https://example.com/remote.jpg'],
        ),
      ]);
      final drive = MockDriveService();
      when(() => drive.deleteRemoteBackup()).thenAnswer((_) async {});

      final service = DataRightsService(exportDirectory: () async => tempDir);
      await service.deleteAllData(store: store, driveService: drive);

      expect(await store.loadEntries(), isEmpty);
      expect(image.existsSync(), isFalse);
      verify(() => drive.deleteRemoteBackup()).called(1);
    },
  );

  test(
    'deleteAllData leaves local data intact if Drive deletion fails',
    () async {
      final image = File('${tempDir.path}/photo.jpg');
      await image.writeAsBytes([1, 2, 3]);
      final store = InMemoryDiaryEntryStore([
        DiaryEntry(
          id: 'entry-1',
          date: DateTime(2026, 5, 1, 9),
          title: 'Entry',
          content: 'Content',
          mood: '😊',
          imageUrls: [image.path],
        ),
      ]);
      final drive = MockDriveService();
      when(
        () => drive.deleteRemoteBackup(),
      ).thenAnswer((_) async => throw Exception('offline'));

      final service = DataRightsService(exportDirectory: () async => tempDir);

      await expectLater(
        service.deleteAllData(store: store, driveService: drive),
        throwsA(isA<RemoteBackupDeleteException>()),
      );
      expect(await store.loadEntries(), hasLength(1));
      expect(image.existsSync(), isTrue);
    },
  );

  test(
    'deleteAllData clears preferences and attachment directory files',
    () async {
      final orphanRecording = File(
        '${tempDir.path}/entry_recordings/orphan.m4a',
      );
      await orphanRecording.create(recursive: true);
      final orphan = File('${tempDir.path}/entry_images/orphan.jpg');
      await orphan.create(recursive: true);
      await orphan.writeAsBytes([1, 2, 3]);
      SharedPreferences.setMockInitialValues({
        'user_name': 'Sam',
        'auto_sync': true,
        'last_sync_at': '2026-05-01T09:00:00.000Z',
        'last_synced_at': '2026-05-01T09:00:00.000Z',
        'last_remote_etag': 'etag',
        'last_remote_version': '1',
        'last_remote_count': 1,
        'backup_encryption_verified': true,
        'purged_entry_ids': ['entry-1'],
      });
      final store = InMemoryDiaryEntryStore([
        DiaryEntry(
          id: 'entry-1',
          date: DateTime(2026, 5, 1, 9),
          title: 'Entry',
          content: 'Content',
          mood: '😊',
        ),
      ]);
      final service = DataRightsService(
        exportDirectory: () async => tempDir,
        documentsDirectory: () async => tempDir,
      );

      await service.deleteAllData(store: store);

      expect(orphan.existsSync(), isFalse);
      expect(orphanRecording.existsSync(), isFalse);
      final prefs = await SharedPreferences.getInstance();
      for (final key in [
        'user_name',
        'auto_sync',
        'last_sync_at',
        'last_synced_at',
        'last_remote_etag',
        'last_remote_version',
        'last_remote_count',
        'backup_encryption_verified',
        'purged_entry_ids',
      ]) {
        expect(prefs.get(key), isNull, reason: key);
      }
    },
  );

  test(
    'shareFile deletes the plaintext export even when sharing fails',
    () async {
      final file = File('${tempDir.path}/diary_export_test.zip');
      await file.writeAsBytes([1, 2, 3]);
      final service = DataRightsService(
        exportDirectory: () async => tempDir,
        shareFile: (file) async => throw Exception('share failed'),
      );

      await expectLater(service.shareFile(file), throwsException);

      expect(file.existsSync(), isFalse);
    },
  );

  test(
    'cleanupStaleTemporaryFiles removes stale exports and temp imports',
    () async {
      final export = File('${tempDir.path}/diary_export_old.zip');
      final importDb = File('${tempDir.path}/temp_import_1_2_3.db');
      final importWal = File('${tempDir.path}/temp_import_1_2_3.db-wal');
      final playback = File('${tempDir.path}/diary_playback/old.m4a');
      final keep = File('${tempDir.path}/keep.txt');
      await export.writeAsBytes([1]);
      await importDb.writeAsBytes([2]);
      await importWal.writeAsBytes([3]);
      await playback.create(recursive: true);
      await playback.writeAsBytes([5]);
      await keep.writeAsBytes([4]);
      final service = DataRightsService(exportDirectory: () async => tempDir);

      await service.cleanupStaleTemporaryFiles();

      expect(export.existsSync(), isFalse);
      expect(importDb.existsSync(), isFalse);
      expect(importWal.existsSync(), isFalse);
      expect(playback.existsSync(), isFalse);
      expect(keep.existsSync(), isTrue);
    },
  );

  test('exportEntries removes older export zips', () async {
    final older = File('${tempDir.path}/diary_export_old.zip');
    await older.writeAsBytes([1]);
    final store = InMemoryDiaryEntryStore();
    final service = DataRightsService(exportDirectory: () async => tempDir);

    final file = await service.exportEntries(store);

    expect(older.existsSync(), isFalse);
    expect(file.existsSync(), isTrue);
  });

  test('deleteAllData while signed out still removes the backup key', () async {
    final key = await BackupCodec.createKey(
      'correct horse battery',
      params: const KdfParams(memoryKib: KdfParams.minMemoryKib, iterations: 1),
    );
    final keys = InMemoryBackupKeyStore(key.material);
    SharedPreferences.setMockInitialValues({
      for (final name in DriveService.localSyncStateKeys) name: 'x',
    });
    final service = DataRightsService(
      exportDirectory: () async => tempDir,
      backupKeyStore: keys,
    );

    // No Drive service: the user is signed out.
    await service.deleteAllData(store: InMemoryDiaryEntryStore());

    expect(keys.material, isNull);
    final prefs = await SharedPreferences.getInstance();
    for (final name in DriveService.localSyncStateKeys) {
      expect(prefs.get(name), isNull, reason: name);
    }
  });

  test('deleteAllData works without a Drive service', () async {
    final store = InMemoryDiaryEntryStore([
      DiaryEntry(
        id: 'entry-1',
        date: DateTime(2026, 5, 1, 9),
        title: 'Entry',
        content: 'Content',
        mood: '😊',
      ),
    ]);
    final service = DataRightsService(exportDirectory: () async => tempDir);

    await service.deleteAllData(store: store);

    expect(await store.loadEntries(), isEmpty);
  });

  test('export ZIP preserves entry fields', () async {
    final store = InMemoryDiaryEntryStore([
      DiaryEntry(
        id: 'entry-1',
        date: DateTime(2026, 5, 1, 9),
        title: 'Title',
        content: 'Content',
        mood: '🚀',
        location: 'Home',
        tags: const ['tag'],
        isArchived: true,
      ),
    ]);
    final service = DataRightsService(exportDirectory: () async => tempDir);

    final file = await service.exportEntries(store);
    final archive = ZipDecoder().decodeBytes(await file.readAsBytes());
    final jsonl = utf8.decode(
      archive.find('diary_export.jsonl')!.content as List<int>,
    );
    final line = jsonDecode(jsonl.trim()) as Map<String, dynamic>;

    expect(line['location'], 'Home');
    expect(line['tags'], ['tag']);
    expect(line['isArchived'], isTrue);
  });
}
