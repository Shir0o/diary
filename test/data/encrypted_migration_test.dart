import 'dart:async';
import 'dart:io';

import 'package:diary/data/purged_entry_log.dart';
import 'package:diary/data/sqlite_diary_entry_store.dart';
import 'package:diary/models/diary_entry.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Stands in for SQLCipher on the host. An "encrypted" file is an ordinary
/// SQLite file holding a `_fake_cipher` table with its key, so it survives
/// renames, rejects the wrong key and refuses to open as plaintext.
class FakeCipherBackend extends SqlCipherBackend {
  static const _garbage = '<not a database>';

  String? cipherVersionResult = '4.6.1 community (fake)';

  /// Errors the next [openEncrypted] calls throw, in order.
  final List<Object> openEncryptedFailures = [];

  Future<String?> _keyOf(String path) async {
    final file = File(path);
    if (!await file.exists() || await file.length() == 0) return null;
    Database? opened;
    try {
      opened = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(readOnly: true, singleInstance: false),
      );
      await opened.rawQuery('SELECT 1 FROM sqlite_master LIMIT 1');
    } catch (_) {
      await opened?.close();
      // Not SQLite at all: unreadable with any key, like real SQLCipher.
      return _garbage;
    }
    final db = opened;
    try {
      final tables = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE name = '_fake_cipher'",
      );
      if (tables.isEmpty) return null;
      final rows = await db.query('_fake_cipher');
      return rows.single['key']! as String;
    } finally {
      await db.close();
    }
  }

  Future<bool> _hasContent(String path) async {
    final file = File(path);
    return await file.exists() && await file.length() > 0;
  }

  @override
  Future<Database> openEncrypted(
    String path,
    String password,
    OpenDatabaseOptions options,
  ) async {
    if (openEncryptedFailures.isNotEmpty) {
      throw openEncryptedFailures.removeAt(0);
    }
    if (await _hasContent(path) && await _keyOf(path) != password) {
      throw StateError('file is not a database');
    }
    return databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: options.version,
        onCreate: (db, version) async {
          await db.execute('CREATE TABLE _fake_cipher (key TEXT)');
          await db.insert('_fake_cipher', {'key': password});
          await options.onCreate!(db, version);
        },
        onUpgrade: options.onUpgrade,
      ),
    );
  }

  @override
  Future<Database> openPlain(String path, OpenDatabaseOptions options) async {
    if (await _hasContent(path) && await _keyOf(path) != null) {
      throw StateError('file is not a database');
    }
    return databaseFactoryFfi.openDatabase(path, options: options);
  }

  @override
  Future<bool> isPlaintextFile(String path) async =>
      await _hasContent(path) && await _keyOf(path) == null;

  @override
  Future<String?> cipherVersion(Database db) async => cipherVersionResult;

  Future<bool> isEncryptedWith(String path, String key) async =>
      await _keyOf(path) == key;
}

class SimulatedFault implements Exception {
  final MigrationStep step;
  SimulatedFault(this.step);
}

DiaryEntry _entry(String id, {DateTime? updatedAt, bool isDeleted = false}) {
  return DiaryEntry(
    id: id,
    date: DateTime(2026, 5, 1, 9),
    title: 'Title $id',
    content: 'Content $id',
    mood: '📝',
    tags: ['tag-$id'],
    isDeleted: isDeleted,
    updatedAt: updatedAt ?? DateTime.utc(2026, 5, 1, 9),
  );
}

void main() {
  const key = 'test-key';
  late Directory dir;
  late String dbPath;
  late FakeCipherBackend backend;

  final original = [_entry('a'), _entry('b'), _entry('c', isDeleted: true)];

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    dir = await Directory.systemTemp.createTemp('diary_migration_test');
    dbPath = p.join(dir.path, 'diary_entries.db');
    backend = FakeCipherBackend();
  });

  tearDown(() async {
    await dir.delete(recursive: true);
  });

  Future<void> writePlaintext(String path, List<DiaryEntry> entries) async {
    final store = SqliteDiaryEntryStore(
      databasePath: path,
      databaseFactory: databaseFactoryFfi,
    );
    await store.saveEntries(entries);
    await store.close();
  }

  Future<void> writeEncrypted(
    String path,
    List<DiaryEntry> entries, {
    String withKey = key,
  }) async {
    final store = SqliteDiaryEntryStore(
      databasePath: path,
      encryptionKey: withKey,
      cipherBackend: backend,
    );
    await store.saveEntries(entries);
    await store.close();
  }

  SqliteDiaryEntryStore encryptedStore({
    Future<void> Function(MigrationStep step)? onStep,
  }) {
    return SqliteDiaryEntryStore(
      databasePath: dbPath,
      encryptionKey: key,
      cipherBackend: backend,
      onMigrationStep: onStep,
    );
  }

  Set<String> fileNames() =>
      dir.listSync().map((entity) => p.basename(entity.path)).toSet();

  Map<String, String> byId(List<DiaryEntry> entries) => {
    for (final entry in entries) entry.id: entry.title,
  };

  /// Opens a clean store and checks the end state every recovery must reach:
  /// all rows present, the database encrypted, no migration files left.
  Future<List<DiaryEntry>> expectFullyMigrated(
    List<DiaryEntry> expected,
  ) async {
    final store = encryptedStore();
    final entries = await store.loadEntries();
    await store.close();
    expect(store.usingPlaintextFallback, isFalse);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getInt(SqliteDiaryEntryStore.fallbackCountPrefsKey), isNull);
    expect(byId(entries), byId(expected));
    expect(await backend.isEncryptedWith(dbPath, key), isTrue);
    expect(fileNames(), {'diary_entries.db'});
    return entries;
  }

  test('migrates a plaintext database and keeps every field', () async {
    await writePlaintext(dbPath, original);

    final entries = await expectFullyMigrated(original);

    final c = entries.firstWhere((entry) => entry.id == 'c');
    expect(c.isDeleted, isTrue);
    expect(c.tags, ['tag-c']);
    expect(c.updatedAt, DateTime.utc(2026, 5, 1, 9));
  });

  group('fault at a migration step', () {
    for (final step in [
      MigrationStep.plaintextRead,
      MigrationStep.migratingBuilt,
      MigrationStep.migratingVerified,
      MigrationStep.plaintextMovedToBackup,
    ]) {
      test(
        '${step.name}: rolls back and uses plaintext this session',
        () async {
          await writePlaintext(dbPath, original);
          final store = encryptedStore(
            onStep: (s) async {
              if (s == step) throw SimulatedFault(s);
            },
          );

          final entries = await store.loadEntries();
          await store.upsertEntry(_entry('written-during-fallback'));
          await store.close();

          expect(store.usingPlaintextFallback, isTrue);
          expect(byId(entries), byId(original));
          expect(await backend.isPlaintextFile(dbPath), isTrue);
          expect(fileNames(), {'diary_entries.db'});
          final prefs = await SharedPreferences.getInstance();
          expect(prefs.getInt(SqliteDiaryEntryStore.fallbackCountPrefsKey), 1);

          await expectFullyMigrated([
            ...original,
            _entry('written-during-fallback'),
          ]);
        },
      );
    }

    test('migratingInstalled: keeps the encrypted db and cleans up '
        'the backup next time', () async {
      await writePlaintext(dbPath, original);
      final store = encryptedStore(
        onStep: (s) async {
          if (s == MigrationStep.migratingInstalled) throw SimulatedFault(s);
        },
      );

      final entries = await store.loadEntries();
      await store.close();

      expect(store.usingPlaintextFallback, isFalse);
      expect(byId(entries), byId(original));
      expect(fileNames(), {'diary_entries.db', 'diary_entries.db.plain.bak'});

      await expectFullyMigrated(original);
    });
  });

  group('app killed at a migration step', () {
    for (final step in [
      MigrationStep.plaintextRead,
      MigrationStep.migratingBuilt,
      MigrationStep.migratingVerified,
      MigrationStep.plaintextMovedToBackup,
      MigrationStep.migratingInstalled,
    ]) {
      test('${step.name}: next launch recovers every row', () async {
        await writePlaintext(dbPath, original);
        final reached = Completer<void>();
        final killed = encryptedStore(
          onStep: (s) {
            if (s != step) return Future.value();
            reached.complete();
            // Never returns, like a process that was killed here. Every
            // database handle is closed at each step.
            return Completer<void>().future;
          },
        );
        unawaited(killed.loadEntries());
        await reached.future;

        await expectFullyMigrated(original);
      });
    }
  });

  test('verification failure (no SQLCipher) keeps plaintext', () async {
    await writePlaintext(dbPath, original);
    backend.cipherVersionResult = '';
    final store = encryptedStore();

    final entries = await store.loadEntries();
    await store.close();

    expect(store.usingPlaintextFallback, isTrue);
    expect(byId(entries), byId(original));
    expect(await backend.isPlaintextFile(dbPath), isTrue);
    expect(fileNames(), {'diary_entries.db'});
  });

  group('files left by an interrupted run', () {
    test('plaintext db + .migrating: discards the copy and migrates', () async {
      await writePlaintext(dbPath, original);
      await writeEncrypted('$dbPath.migrating', [_entry('partial')]);

      await expectFullyMigrated(original);
    });

    test(
      '.plain.bak + .migrating, no db: restores the backup and migrates',
      () async {
        await writePlaintext('$dbPath.plain.bak', original);
        await writeEncrypted('$dbPath.migrating', [_entry('partial')]);

        await expectFullyMigrated(original);
      },
    );

    test('.plain.bak only (v0.5.0 crash): restores and migrates', () async {
      await writePlaintext('$dbPath.plain.bak', original);

      await expectFullyMigrated(original);
    });

    test('encrypted db + .plain.bak (v0.5.0 leftover): merges, newer '
        'updatedAt wins, deletes the backup', () async {
      // Encrypted db first: writing it next to a backup would recover it.
      final older = DateTime.utc(2026, 5, 1);
      final newer = DateTime.utc(2026, 6, 1);
      await writeEncrypted(dbPath, [
        _entry('written-after-crash'),
        _entry(
          'edited-after-crash',
          updatedAt: newer,
        ).copyWith(title: 'edited'),
        _entry('newer-in-backup', updatedAt: older).copyWith(title: 'stale'),
      ]);
      await writePlaintext('$dbPath.plain.bak', [
        _entry('only-in-backup'),
        _entry('edited-after-crash', updatedAt: older),
        _entry('newer-in-backup', updatedAt: newer).copyWith(title: 'backup'),
      ]);

      final entries = await expectFullyMigrated([
        _entry('only-in-backup'),
        _entry('written-after-crash'),
        _entry('edited-after-crash').copyWith(title: 'edited'),
        _entry('newer-in-backup').copyWith(title: 'backup'),
      ]);
      expect(entries, hasLength(4));
    });

    test('killed after merging a leftover backup: merges again', () async {
      // Encrypted db first: writing it next to a backup would recover it.
      await writeEncrypted(dbPath, [_entry('written-after-crash')]);
      await writePlaintext('$dbPath.plain.bak', original);
      final reached = Completer<void>();
      final killed = encryptedStore(
        onStep: (s) {
          if (s != MigrationStep.backupMerged) return Future.value();
          reached.complete();
          return Completer<void>().future;
        },
      );
      unawaited(killed.loadEntries());
      await reached.future;

      await expectFullyMigrated([...original, _entry('written-after-crash')]);
    });

    test('unopenable db + .plain.bak: moves db aside and restores the '
        'backup', () async {
      await writeEncrypted(dbPath, [_entry('other-key')], withKey: 'old-key');
      await writePlaintext('$dbPath.plain.bak', original);

      final store = encryptedStore();
      final entries = await store.loadEntries();
      await store.close();

      expect(byId(entries), byId(original));
      expect(await backend.isEncryptedWith(dbPath, key), isTrue);
      final names = fileNames();
      expect(names, contains('diary_entries.db'));
      expect(names.where((n) => n.contains('.plain.bak')), isEmpty);
      final aside = names.singleWhere((n) => n.contains('.unreadable-'));
      expect(
        await backend.isEncryptedWith(p.join(dir.path, aside), 'old-key'),
        isTrue,
      );
    });
  });

  group('database that cannot be opened with the key', () {
    test('wrong key: open throws DatabaseUnreadableException', () async {
      await writeEncrypted(dbPath, original, withKey: 'old-key');

      await expectLater(
        encryptedStore().open(),
        throwsA(isA<DatabaseUnreadableException>()),
      );
      expect(await backend.isEncryptedWith(dbPath, 'old-key'), isTrue);
      expect(fileNames(), {'diary_entries.db'});
    });

    test(
      'short garbage file: open throws DatabaseUnreadableException',
      () async {
        await File(dbPath).writeAsBytes([1, 2, 3, 4, 5]);
        expect(
          await SqliteDiaryEntryStore.encryptedDatabaseExists(
            databasePath: dbPath,
          ),
          isTrue,
        );

        await expectLater(
          encryptedStore().open(),
          throwsA(isA<DatabaseUnreadableException>()),
        );
        expect(await File(dbPath).readAsBytes(), [1, 2, 3, 4, 5]);
      },
    );

    test('Start fresh moves it aside and opens an empty diary', () async {
      await writeEncrypted(dbPath, original, withKey: 'old-key');
      final aside = await SqliteDiaryEntryStore.moveUnreadableDatabaseAside(
        databasePath: dbPath,
      );

      final store = encryptedStore();
      expect(await store.loadEntries(), isEmpty);
      await store.close();
      expect(await backend.isEncryptedWith(dbPath, key), isTrue);
      expect(await backend.isEncryptedWith(aside, 'old-key'), isTrue);
    });

    test(
      'a temporary error while merging keeps both files and retries',
      () async {
        await writeEncrypted(dbPath, [_entry('written-after-crash')]);
        await writePlaintext('$dbPath.plain.bak', original);
        backend.openEncryptedFailures.add(StateError('disk I/O error'));

        final store = encryptedStore();
        final entries = await store.loadEntries();
        await store.close();

        expect(byId(entries), byId([_entry('written-after-crash')]));
        expect(fileNames(), {'diary_entries.db', 'diary_entries.db.plain.bak'});

        await expectFullyMigrated([...original, _entry('written-after-crash')]);
      },
    );

    test(
      'killed between moving the db aside and restoring the backup',
      () async {
        await writeEncrypted('$dbPath.unreadable-1', [
          _entry('x'),
        ], withKey: 'old-key');
        await writePlaintext('$dbPath.plain.bak', original);

        final store = encryptedStore();
        final entries = await store.loadEntries();
        await store.close();

        expect(byId(entries), byId(original));
        expect(fileNames(), {
          'diary_entries.db',
          'diary_entries.db.unreadable-1',
        });
        expect(
          await backend.isEncryptedWith('$dbPath.unreadable-1', 'old-key'),
          isTrue,
        );
      },
    );

    test(
      'killed inside moveUnreadableDatabaseAside (journal moved, db not)',
      () async {
        await writeEncrypted(dbPath, [_entry('x')], withKey: 'old-key');
        await writePlaintext('$dbPath.plain.bak', original);
        // The journal had already been renamed when the app died.
        await File('$dbPath.unreadable-1-journal').writeAsBytes([9, 9, 9]);

        final store = encryptedStore();
        final entries = await store.loadEntries();
        await store.close();

        expect(byId(entries), byId(original));
        final names = fileNames();
        expect(names, contains('diary_entries.db.unreadable-1-journal'));
        final aside = names.singleWhere(
          (n) => n.contains('.unreadable-') && !n.endsWith('-journal'),
        );
        expect(
          await backend.isEncryptedWith(p.join(dir.path, aside), 'old-key'),
          isTrue,
        );
        expect(names.where((n) => n.contains('.plain.bak')), isEmpty);
      },
    );
  });

  group('purged entry log', () {
    test('permanent deletes and auto-purge record ids', () async {
      final store = encryptedStore();
      await store.saveEntries([
        _entry('a'),
        _entry('b'),
        _entry('old-trash', isDeleted: true, updatedAt: DateTime.utc(2020)),
        _entry('new-trash', isDeleted: true, updatedAt: DateTime.utc(2030)),
      ]);

      await store.permanentlyDeleteEntry('a');
      await store.permanentlyDeleteEntries(['b']);
      await store.deleteEntriesDeletedBefore(DateTime.utc(2025));
      await store.close();

      final prefs = await SharedPreferences.getInstance();
      expect(PurgedEntryLog.load(prefs), {'a', 'b', 'old-trash'});
    });
  });

  group('key-lost helpers', () {
    test('plaintextBackupExists sees a leftover .plain.bak', () async {
      expect(
        await SqliteDiaryEntryStore.plaintextBackupExists(databasePath: dbPath),
        isFalse,
      );
      await writePlaintext('$dbPath.plain.bak', original);
      expect(
        await SqliteDiaryEntryStore.plaintextBackupExists(databasePath: dbPath),
        isTrue,
      );
    });
    test('encryptedDatabaseExists only for a non-plaintext file', () async {
      expect(
        await SqliteDiaryEntryStore.encryptedDatabaseExists(
          databasePath: dbPath,
        ),
        isFalse,
      );

      await File(dbPath).writeAsBytes([]);
      expect(
        await SqliteDiaryEntryStore.encryptedDatabaseExists(
          databasePath: dbPath,
        ),
        isFalse,
      );

      await File(dbPath).delete();
      await writePlaintext(dbPath, original);
      expect(
        await SqliteDiaryEntryStore.encryptedDatabaseExists(
          databasePath: dbPath,
        ),
        isFalse,
      );

      await File(dbPath).writeAsBytes(List<int>.generate(4096, (i) => i % 7));
      expect(
        await SqliteDiaryEntryStore.encryptedDatabaseExists(
          databasePath: dbPath,
        ),
        isTrue,
      );
    });

    test(
      'moveUnreadableDatabaseAside keeps the file and its journal',
      () async {
        final bytes = List<int>.generate(4096, (i) => i % 7);
        await File(dbPath).writeAsBytes(bytes);
        await File('$dbPath-wal').writeAsBytes([1, 2, 3]);

        final moved = await SqliteDiaryEntryStore.moveUnreadableDatabaseAside(
          databasePath: dbPath,
        );

        expect(await File(dbPath).exists(), isFalse);
        expect(await File('$dbPath-wal').exists(), isFalse);
        expect(await File(moved).readAsBytes(), bytes);
        expect(await File('$moved-wal').readAsBytes(), [1, 2, 3]);
      },
    );
  });
}
