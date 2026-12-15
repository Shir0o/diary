import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:diary/data/diary_entry_store.dart';
import 'package:diary/data/in_memory_diary_entry_store.dart';
import 'package:diary/models/diary_entry.dart';
import 'package:diary/services/data_rights_service.dart';
import 'package:diary/services/drive_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class MockDriveService extends Mock implements DriveService {}

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('diary_export_test');
  });

  tearDown(() async {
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
      await service.shareFile(file);

      expect(file.existsSync(), isTrue);
      expect(shared, file);
      expect(file.path, endsWith('.zip'));
      final archive = ZipDecoder().decodeBytes(await file.readAsBytes());
      final exportEntry = archive.find('diary_export.jsonl');
      expect(exportEntry, isNotNull);
      final exported = DiaryEntryStore.fromJSONL(
        utf8.decode(exportEntry!.content as List<int>),
      );
      expect(exported.map((e) => e.id), containsAll(['active', 'trashed']));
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
        throwsException,
      );
      expect(await store.loadEntries(), hasLength(1));
      expect(image.existsSync(), isTrue);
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
