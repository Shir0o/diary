import 'dart:io';

import 'package:diary/data/sqlite_diary_entry_store.dart';
import 'package:diary/models/diary_entry.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SqliteDiaryEntryStore store;

  setUp(() {
    sqfliteFfiInit();
    store = SqliteDiaryEntryStore(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
  });

  tearDown(() async {
    await store.close();
  });

  test('seeds entries only when the database is empty', () async {
    final seedEntries = [
      DiaryEntry(
        id: 'older',
        date: DateTime(2026, 4, 23, 9),
        title: 'Older',
        content: 'Older content',
        mood: '📝',
      ),
      DiaryEntry(
        id: 'newer',
        date: DateTime(2026, 4, 24, 9),
        title: 'Newer',
        content: 'Newer content',
        mood: '🚀',
      ),
    ];

    await store.seedEntriesIfEmpty(seedEntries);
    await store.seedEntriesIfEmpty([
      DiaryEntry(
        id: 'ignored',
        date: DateTime(2026, 4, 25, 9),
        title: 'Ignored',
        content: 'Ignored content',
        mood: '☕',
      ),
    ]);

    final entries = await store.loadEntries();

    expect(entries.map((entry) => entry.id), ['newer', 'older']);
  });

  test('upserts an entry by id', () async {
    final original = DiaryEntry(
      id: 'entry-1',
      date: DateTime(2026, 4, 24, 9),
      title: 'Original',
      content: 'Original content',
      mood: '📝',
      location: 'Desk',
      imageUrls: const ['image-a'],
    );
    final updated = original.copyWith(
      title: 'Updated',
      content: 'Updated content',
      imageUrls: const ['image-b'],
    );

    await store.upsertEntry(original);
    await store.upsertEntry(updated);

    final entries = await store.loadEntries();

    expect(entries, hasLength(1));
    expect(entries.single.title, 'Updated');
    expect(entries.single.content, 'Updated content');
    expect(entries.single.location, 'Desk');
    expect(entries.single.imageUrls, ['image-b']);
  });

  test('deletes an entry by id', () async {
    final keep = DiaryEntry(
      id: 'keep',
      date: DateTime(2026, 4, 24, 9),
      title: 'Keep',
      content: 'Keep content',
      mood: '📝',
    );
    final remove = DiaryEntry(
      id: 'remove',
      date: DateTime(2026, 4, 23, 9),
      title: 'Remove',
      content: 'Remove content',
      mood: '🚀',
    );

    await store.upsertEntry(keep);
    await store.upsertEntry(remove);

    await store.deleteEntry('remove');

    final entries = await store.loadEntries();
    expect(entries.map((entry) => entry.id), ['keep']);
  });

  test('deleting a missing id is a no-op', () async {
    await store.deleteEntry('does-not-exist');
    final entries = await store.loadEntries();
    expect(entries, isEmpty);
  });

  test(
    'permanently deleting an entry removes its unreferenced photo',
    () async {
      final dir = await Directory.systemTemp.createTemp('diary_photo_delete');
      addTearDown(() => dir.delete(recursive: true));
      final photo = File('${dir.path}/photo.jpg');
      await photo.writeAsBytes([1, 2, 3]);
      final entry = DiaryEntry(
        id: 'with-photo',
        date: DateTime(2026, 4, 24, 9),
        title: 'Photo entry',
        content: 'Photo content',
        mood: '📝',
        imageUrls: [photo.path, 'https://example.com/remote.jpg'],
      );
      await store.upsertEntry(entry);

      await store.permanentlyDeleteEntry(entry.id);

      expect(await store.loadEntries(), isEmpty);
      expect(photo.existsSync(), isFalse);
    },
  );

  test('a diary from before recordings opens with none', () async {
    final dir = await Directory.systemTemp.createTemp('diary_v5');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/diary_entries.db';
    final old = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 5,
        onCreate: (db, _) => db.execute('''
          CREATE TABLE entries (
            id TEXT PRIMARY KEY,
            date TEXT NOT NULL,
            title TEXT NOT NULL,
            content TEXT NOT NULL,
            mood TEXT NOT NULL,
            location TEXT,
            image_urls TEXT NOT NULL,
            tags TEXT NOT NULL DEFAULT '[]',
            is_archived INTEGER NOT NULL DEFAULT 0,
            is_deleted INTEGER NOT NULL DEFAULT 0,
            updated_at TEXT
          )
        '''),
      ),
    );
    await old.insert('entries', {
      'id': 'old',
      'date': '2026-04-24T09:00:00.000',
      'title': 'Old',
      'content': 'Old content',
      'mood': '📝',
      'image_urls': '[]',
    });
    await old.close();

    final upgraded = SqliteDiaryEntryStore(
      databaseFactory: databaseFactoryFfi,
      databasePath: path,
    );
    addTearDown(upgraded.close);

    final entry = (await upgraded.loadEntries()).single;
    expect(entry.content, 'Old content');
    expect(entry.recordings, isEmpty);
  });

  test('a recording is saved with its entry and deleted for good', () async {
    final dir = await Directory.systemTemp.createTemp('diary_recording');
    addTearDown(() => dir.delete(recursive: true));
    final recording = File('${dir.path}/voice.m4a');
    await recording.writeAsBytes([1, 2, 3]);
    final entry = DiaryEntry(
      id: 'with-recording',
      date: DateTime(2026, 4, 24, 9),
      title: 'Voice recording',
      content: '',
      mood: '📝',
      recordings: [VoiceRecording(path: recording.path, seconds: 65)],
    );
    await store.upsertEntry(entry);
    final saved = (await store.loadEntries()).single.recordings.single;
    expect(saved.path, recording.path);
    expect(saved.seconds, 65);

    await store.permanentlyDeleteEntry(entry.id);

    expect(recording.existsSync(), isFalse);
  });

  test('purged trashed entries remove their unreferenced photos', () async {
    final dir = await Directory.systemTemp.createTemp('diary_photo_purge');
    addTearDown(() => dir.delete(recursive: true));
    final photo = File('${dir.path}/photo.jpg');
    await photo.writeAsBytes([1, 2, 3]);
    final now = DateTime.now().toUtc();
    final trashed = DiaryEntry(
      id: 'trashed-photo',
      date: now.subtract(const Duration(days: 40)),
      title: 'Trashed',
      content: 'Trashed content',
      mood: '📝',
      imageUrls: [photo.path],
      isDeleted: true,
      updatedAt: now.subtract(const Duration(days: 35)),
    );
    await store.upsertEntry(trashed);

    await store.deleteEntriesDeletedBefore(
      now.subtract(const Duration(days: 30)),
    );

    expect(await store.loadEntries(), isEmpty);
    expect(photo.existsSync(), isFalse);
  });

  test(
    'a photo shared by another entry is kept until it is unreferenced',
    () async {
      final dir = await Directory.systemTemp.createTemp('diary_photo_shared');
      addTearDown(() => dir.delete(recursive: true));
      final photo = File('${dir.path}/shared.jpg');
      await photo.writeAsBytes([1, 2, 3]);
      final first = DiaryEntry(
        id: 'first',
        date: DateTime(2026, 4, 24, 9),
        title: 'First',
        content: 'First content',
        mood: '📝',
        imageUrls: [photo.path],
      );
      final second = first.copyWith(id: 'second', title: 'Second');
      await store.upsertEntry(first);
      await store.upsertEntry(second);

      await store.permanentlyDeleteEntries(['first']);
      expect(photo.existsSync(), isTrue);

      await store.permanentlyDeleteEntries(['second']);
      expect(photo.existsSync(), isFalse);
    },
  );

  test('deleteAllEntries removes every entry', () async {
    await store.upsertEntry(
      DiaryEntry(
        id: 'keep',
        date: DateTime(2026, 4, 24, 9),
        title: 'Keep',
        content: 'Keep content',
        mood: '📝',
      ),
    );

    await store.deleteAllEntries();

    expect(await store.loadEntries(), isEmpty);
  });
}
