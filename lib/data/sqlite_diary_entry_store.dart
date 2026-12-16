import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_sqlcipher/sqflite.dart' as sqlcipher;

import '../models/diary_entry.dart';
import 'diary_entry_store.dart';

/// Points in the plaintext → SQLCipher migration. [SqliteDiaryEntryStore]
/// reports each one after it completes, so tests can inject a fault there.
enum MigrationStep {
  /// Plaintext rows read and the plaintext database closed.
  plaintextRead,

  /// `.migrating` written and closed.
  migratingBuilt,

  /// `.migrating` passed verification.
  migratingVerified,

  /// Plaintext database renamed to `.plain.bak`.
  plaintextMovedToBackup,

  /// `.migrating` renamed to the database path.
  migratingInstalled,

  /// A leftover `.plain.bak` merged into the database.
  backupMerged,
}

/// Opens SQLCipher and plaintext databases and inspects database files.
/// Tests replace it so the migration can run on the host without SQLCipher.
class SqlCipherBackend {
  const SqlCipherBackend();

  Future<sqflite.Database> openEncrypted(
    String path,
    String password,
    sqflite.OpenDatabaseOptions options,
  ) {
    return sqlcipher.openDatabase(
      path,
      version: options.version,
      onCreate: options.onCreate,
      onUpgrade: options.onUpgrade,
      password: password,
    );
  }

  Future<sqflite.Database> openPlain(
    String path,
    sqflite.OpenDatabaseOptions options,
  ) {
    return sqflite.databaseFactory.openDatabase(path, options: options);
  }

  /// Whether [path] exists and starts with the plaintext SQLite header.
  Future<bool> isPlaintextFile(String path) =>
      SqliteDiaryEntryStore.hasPlaintextHeader(path);

  /// The linked SQLCipher version, or null when plain SQLite answered.
  Future<String?> cipherVersion(sqflite.Database db) async {
    final rows = await db.rawQuery('PRAGMA cipher_version');
    if (rows.isEmpty) return null;
    return rows.first.values.first as String?;
  }
}

class SqliteDiaryEntryStore implements DiaryEntryStore {
  static const _databaseName = 'diary_entries.db';
  static const _databaseVersion = 5;
  static const _entriesTable = 'entries';
  static const _plaintextHeader = 'SQLite format 3\u0000';
  static const _migratingSuffix = '.migrating';
  static const _backupSuffix = '.plain.bak';
  static const _sidecarSuffixes = ['-wal', '-shm', '-journal'];

  final String? databasePath;
  final sqflite.DatabaseFactory? databaseFactory;
  final String? encryptionKey;
  final SqlCipherBackend? _cipherBackend;
  final Future<void> Function(MigrationStep step)? _onMigrationStep;

  sqflite.Database? _database;
  Future<sqflite.Database>? _opening;
  bool _usingPlaintextFallback = false;

  SqliteDiaryEntryStore({
    this.databasePath,
    this.databaseFactory,
    this.encryptionKey,
    @visibleForTesting SqlCipherBackend? cipherBackend,
    @visibleForTesting
    Future<void> Function(MigrationStep step)? onMigrationStep,
  }) : _cipherBackend = cipherBackend,
       _onMigrationStep = onMigrationStep;

  /// True when encryption was requested but the migration failed, so this
  /// session uses the plaintext database. The migration retries next open.
  bool get usingPlaintextFallback => _usingPlaintextFallback;

  static bool get _supportsSqlCipher {
    if (kIsWeb) return false;
    return Platform.isAndroid || Platform.isIOS || Platform.isMacOS;
  }

  static Future<String> _defaultDatabasePath() async =>
      p.join(await sqflite.getDatabasesPath(), _databaseName);

  /// Whether [path] exists and starts with the plaintext SQLite header.
  static Future<bool> hasPlaintextHeader(String path) async {
    final file = File(path);
    if (!await file.exists()) return false;
    final raf = await file.open();
    try {
      final bytes = await raf.read(16);
      return utf8.decode(bytes, allowMalformed: true) == _plaintextHeader;
    } finally {
      await raf.close();
    }
  }

  /// Whether a non-empty database file exists that is not plaintext SQLite,
  /// so it can only be opened with the existing key.
  static Future<bool> encryptedDatabaseExists({String? databasePath}) async {
    if (databasePath == null && !_supportsSqlCipher) return false;
    final path = databasePath ?? await _defaultDatabasePath();
    final file = File(path);
    if (!await file.exists() || await file.length() == 0) return false;
    return !await hasPlaintextHeader(path);
  }

  /// Renames the database and its journal files to `.unreadable-<time>`
  /// next to it. Nothing is deleted. Returns the new database path.
  static Future<String> moveUnreadableDatabaseAside({
    String? databasePath,
  }) async {
    final path = databasePath ?? await _defaultDatabasePath();
    final target =
        '$path.unreadable-${DateTime.now().toUtc().millisecondsSinceEpoch}';
    for (final suffix in ['', ..._sidecarSuffixes]) {
      final file = File('$path$suffix');
      if (await file.exists()) await file.rename('$target$suffix');
    }
    return target;
  }

  @override
  Future<List<DiaryEntry>> loadEntries() async {
    final db = await _openDatabase();
    final rows = await db.query(_entriesTable, orderBy: 'date DESC');
    return rows.map(_entryFromRow).toList();
  }

  @override
  Future<void> upsertEntry(DiaryEntry entry) async {
    final db = await _openDatabase();
    await db.insert(
      _entriesTable,
      _entryToRow(entry),
      conflictAlgorithm: sqflite.ConflictAlgorithm.replace,
    );
  }

  @override
  Future<void> deleteEntry(String id) async {
    final db = await _openDatabase();
    await db.delete(_entriesTable, where: 'id = ?', whereArgs: [id]);
  }

  @override
  Future<void> trashEntry(String id, bool isDeleted) async {
    final db = await _openDatabase();
    await db.update(
      _entriesTable,
      {
        'is_deleted': isDeleted ? 1 : 0,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  @override
  Future<void> permanentlyDeleteEntry(String id) async {
    final db = await _openDatabase();
    await db.delete(_entriesTable, where: 'id = ?', whereArgs: [id]);
  }

  @override
  Future<void> permanentlyDeleteEntries(List<String> ids) async {
    if (ids.isEmpty) return;
    final db = await _openDatabase();
    final batch = db.batch();
    for (final id in ids) {
      batch.delete(_entriesTable, where: 'id = ?', whereArgs: [id]);
    }
    await batch.commit(noResult: true);
  }

  @override
  Future<void> archiveEntry(String id, bool isArchived) async {
    final db = await _openDatabase();
    await db.update(
      _entriesTable,
      {
        'is_archived': isArchived ? 1 : 0,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  @override
  Future<void> deleteEntriesDeletedBefore(DateTime cutoff) async {
    final db = await _openDatabase();
    await db.delete(
      _entriesTable,
      where: 'is_deleted = 1 AND updated_at < ?',
      whereArgs: [cutoff.toIso8601String()],
    );
  }

  @override
  Future<void> seedEntriesIfEmpty(List<DiaryEntry> entries) async {
    final db = await _openDatabase();
    final countRows = await db.rawQuery(
      'SELECT COUNT(*) AS count FROM $_entriesTable',
    );
    final count = sqflite.Sqflite.firstIntValue(countRows) ?? 0;
    if (count > 0) return;

    final batch = db.batch();
    for (final entry in entries) {
      batch.insert(
        _entriesTable,
        _entryToRow(entry),
        conflictAlgorithm: sqflite.ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  @override
  Future<void> saveEntries(List<DiaryEntry> entries) async {
    final db = await _openDatabase();
    final batch = db.batch();
    for (final entry in entries) {
      batch.insert(
        _entriesTable,
        _entryToRow(entry),
        conflictAlgorithm: sqflite.ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  @override
  Future<void> deleteAllEntries() async {
    final db = await _openDatabase();
    await db.delete(_entriesTable);
  }

  @override
  Future<void> close() async {
    await _database?.close();
    _database = null;
  }

  sqflite.OpenDatabaseOptions get _openOptions => sqflite.OpenDatabaseOptions(
    version: _databaseVersion,
    onCreate: _createSchema,
    onUpgrade: _onUpgrade,
  );

  Future<sqflite.Database> _openDatabase() {
    final existingDatabase = _database;
    if (existingDatabase != null) return Future.value(existingDatabase);
    // Concurrent callers share one open, so the migration never runs twice.
    return _opening ??= _openOnce().whenComplete(() => _opening = null);
  }

  Future<sqflite.Database> _openOnce() async {
    final path = databasePath ?? await _defaultDatabasePath();
    final key = encryptionKey;
    final backend =
        _cipherBackend ??
        (databaseFactory == null && _supportsSqlCipher
            ? const SqlCipherBackend()
            : null);

    if (key != null && backend != null) {
      return _database = await _openEncrypted(path, key, backend);
    }

    final factory = databaseFactory ?? sqflite.databaseFactory;
    return _database = await factory.openDatabase(path, options: _openOptions);
  }

  /// Finishes or undoes an interrupted migration, migrates a plaintext
  /// database, then opens the database. If any of that fails while the
  /// plaintext database is still in place, this session uses it unencrypted.
  ///
  /// Files found on open, and what happens:
  /// - plaintext db + `.migrating`: delete `.migrating`, migrate again.
  /// - `.plain.bak` + `.migrating`, no db: rename `.plain.bak` back, delete
  ///   `.migrating`, migrate again.
  /// - `.plain.bak` only (v0.5.0 crash): rename it back, migrate.
  /// - db + `.plain.bak` (killed before cleanup, or a v0.5.0 leftover): merge
  ///   the backup rows into db (newer `updatedAt` wins), verify, delete it.
  Future<sqflite.Database> _openEncrypted(
    String path,
    String key,
    SqlCipherBackend backend,
  ) async {
    _usingPlaintextFallback = false;
    try {
      await _restorePlaintextSource(path, backend);
      if (await File('$path$_backupSuffix').exists()) {
        await _mergeLeftoverBackup(path, key, backend);
      }
      if (await backend.isPlaintextFile(path)) {
        await _migratePlaintext(path, key, backend);
      }
    } catch (error, stackTrace) {
      debugPrint('Diary database migration failed: $error\n$stackTrace');
      await _restorePlaintextSource(path, backend);
    }

    if (await backend.isPlaintextFile(path)) {
      _usingPlaintextFallback = true;
      return backend.openPlain(path, _openOptions);
    }
    return backend.openEncrypted(path, key, _openOptions);
  }

  /// Puts the plaintext source back at [path] if a crash left it in
  /// `.plain.bak`, and drops a `.migrating` copy whose source still exists.
  Future<void> _restorePlaintextSource(
    String path,
    SqlCipherBackend backend,
  ) async {
    final backup = File('$path$_backupSuffix');
    if (!await File(path).exists() && await backup.exists()) {
      // Journals without their database would be replayed into the backup.
      await _deleteFiles(path, _sidecarSuffixes);
      await backup.rename(path);
    }
    final migrating = File('$path$_migratingSuffix');
    if (await migrating.exists() &&
        (await backend.isPlaintextFile(path) || await backup.exists())) {
      await _deleteFiles('$path$_migratingSuffix', ['', ..._sidecarSuffixes]);
    }
  }

  Future<void> _migratePlaintext(
    String path,
    String key,
    SqlCipherBackend backend,
  ) async {
    final rows = await _readPlaintextRows(path, backend);
    await _step(MigrationStep.plaintextRead);

    final migratingPath = '$path$_migratingSuffix';
    await _deleteFiles(migratingPath, ['', ..._sidecarSuffixes]);
    final migrating = await backend.openEncrypted(
      migratingPath,
      key,
      _openOptions,
    );
    try {
      final batch = migrating.batch();
      for (final row in rows) {
        batch.insert(
          _entriesTable,
          row,
          conflictAlgorithm: sqflite.ConflictAlgorithm.replace,
        );
      }
      await batch.commit(noResult: true);
    } finally {
      await migrating.close();
    }
    await _step(MigrationStep.migratingBuilt);

    await _verifyEncryptedCopy(migratingPath, key, rows, backend);
    await _step(MigrationStep.migratingVerified);

    final backupPath = '$path$_backupSuffix';
    await File(path).rename(backupPath);
    await _step(MigrationStep.plaintextMovedToBackup);
    await File(migratingPath).rename(path);
    await _step(MigrationStep.migratingInstalled);
    await _deleteFiles(backupPath, ['', ..._sidecarSuffixes]);
  }

  Future<void> _verifyEncryptedCopy(
    String path,
    String key,
    List<Map<String, Object?>> sourceRows,
    SqlCipherBackend backend,
  ) async {
    if (await backend.isPlaintextFile(path)) {
      throw StateError('Encrypted copy has a plaintext header.');
    }
    final db = await backend.openEncrypted(path, key, _openOptions);
    try {
      final cipherVersion = await backend.cipherVersion(db);
      if (cipherVersion == null || cipherVersion.isEmpty) {
        throw StateError('SQLCipher is not active.');
      }
      final integrity = await db.rawQuery('PRAGMA integrity_check');
      if (integrity.length != 1 || integrity.first.values.first != 'ok') {
        throw StateError('Encrypted copy failed integrity_check.');
      }
      final copiedRows = await db.query(_entriesTable);
      if (copiedRows.length != sourceRows.length) {
        throw StateError(
          'Encrypted copy has ${copiedRows.length} rows, '
          'expected ${sourceRows.length}.',
        );
      }
      if (_canonicalRows(copiedRows) != _canonicalRows(sourceRows)) {
        throw StateError('Encrypted copy content differs from the source.');
      }
    } finally {
      await db.close();
    }
  }

  /// Merges a leftover `.plain.bak` into the database at [path]. If that
  /// database cannot be opened with the key, it is moved aside (not deleted)
  /// and the backup takes its place, to be migrated next.
  Future<void> _mergeLeftoverBackup(
    String path,
    String key,
    SqlCipherBackend backend,
  ) async {
    final backupPath = '$path$_backupSuffix';
    final backupRows = await _readPlaintextRows(backupPath, backend);

    sqflite.Database? target;
    try {
      target = await backend.isPlaintextFile(path)
          ? await backend.openPlain(path, _openOptions)
          : await backend.openEncrypted(path, key, _openOptions);
      await target.rawQuery('SELECT COUNT(*) FROM $_entriesTable');
    } catch (error) {
      debugPrint('Database next to $_backupSuffix is unreadable: $error');
      await target?.close();
      await moveUnreadableDatabaseAside(databasePath: path);
      await File(backupPath).rename(path);
      return;
    }

    try {
      final current = (await target.query(
        _entriesTable,
      )).map(_entryFromRow).toList();
      final fromBackup = Set<DiaryEntry>.identity()
        ..addAll(backupRows.map(_entryFromRow));
      final winners = DiaryEntryStore.merge(
        current,
        fromBackup.toList(),
      ).where(fromBackup.contains);
      final batch = target.batch();
      for (final entry in winners) {
        batch.insert(
          _entriesTable,
          _entryToRow(entry),
          conflictAlgorithm: sqflite.ConflictAlgorithm.replace,
        );
      }
      await batch.commit(noResult: true);

      final ids = (await target.query(
        _entriesTable,
        columns: ['id'],
      )).map((row) => row['id']).toSet();
      final missing = backupRows.where((row) => !ids.contains(row['id']));
      if (missing.isNotEmpty) {
        throw StateError('${missing.length} backup rows missing after merge.');
      }
      final integrity = await target.rawQuery('PRAGMA integrity_check');
      if (integrity.length != 1 || integrity.first.values.first != 'ok') {
        throw StateError('Merged database failed integrity_check.');
      }
    } finally {
      await target.close();
    }
    await _step(MigrationStep.backupMerged);
    await _deleteFiles(backupPath, ['', ..._sidecarSuffixes]);
  }

  /// Reads every row of the plaintext database at [path] after
  /// checkpointing it, then closes it and removes its empty WAL files so the
  /// main file alone holds all the data.
  Future<List<Map<String, Object?>>> _readPlaintextRows(
    String path,
    SqlCipherBackend backend,
  ) async {
    final db = await backend.openPlain(path, _openOptions);
    final List<Map<String, Object?>> rows;
    try {
      await db.rawQuery('PRAGMA wal_checkpoint(TRUNCATE)');
      rows = await db.query(_entriesTable);
    } finally {
      await db.close();
    }
    for (final suffix in ['-wal', '-journal']) {
      final file = File('$path$suffix');
      if (await file.exists() && await file.length() > 0) {
        throw StateError('$path$suffix still holds data after close.');
      }
    }
    await _deleteFiles(path, _sidecarSuffixes);
    return rows;
  }

  Future<void> _step(MigrationStep step) async {
    await _onMigrationStep?.call(step);
  }

  static Future<void> _deleteFiles(String path, List<String> suffixes) async {
    for (final suffix in suffixes) {
      final file = File('$path$suffix');
      if (await file.exists()) await file.delete();
    }
  }

  /// Rows sorted by id with columns sorted by name, so two databases whose
  /// columns were added in a different order still compare equal.
  static String _canonicalRows(List<Map<String, Object?>> rows) {
    final sorted = [...rows]
      ..sort((a, b) => (a['id']! as String).compareTo(b['id']! as String));
    return jsonEncode([
      for (final row in sorted)
        [
          for (final column in row.keys.toList()..sort()) [column, row[column]],
        ],
    ]);
  }

  Future<void> _createSchema(sqflite.Database db, int version) async {
    await db.execute('''
      CREATE TABLE $_entriesTable (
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
    ''');
    await db.execute(
      'CREATE INDEX idx_entries_date ON $_entriesTable(date DESC)',
    );
  }

  Future<void> _onUpgrade(
    sqflite.Database db,
    int oldVersion,
    int newVersion,
  ) async {
    if (oldVersion < 2) {
      await db.execute(
        'ALTER TABLE $_entriesTable ADD COLUMN is_archived INTEGER NOT NULL DEFAULT 0',
      );
    }
    if (oldVersion < 3) {
      await db.execute(
        'ALTER TABLE $_entriesTable ADD COLUMN is_deleted INTEGER NOT NULL DEFAULT 0',
      );
    }
    if (oldVersion < 4) {
      await db.execute('ALTER TABLE $_entriesTable ADD COLUMN updated_at TEXT');
      await db.execute(
        'UPDATE $_entriesTable SET updated_at = date WHERE updated_at IS NULL',
      );
    }
    if (oldVersion < 5) {
      await db.execute(
        'ALTER TABLE $_entriesTable ADD COLUMN tags TEXT NOT NULL DEFAULT \'[]\'',
      );
    }
  }

  Map<String, Object?> _entryToRow(DiaryEntry entry) {
    return {
      'id': entry.id,
      'date': entry.date.toIso8601String(),
      'title': entry.title,
      'content': entry.content,
      'mood': entry.mood,
      'location': entry.location,
      'image_urls': jsonEncode(entry.imageUrls),
      'tags': jsonEncode(entry.tags),
      'is_archived': entry.isArchived ? 1 : 0,
      'is_deleted': entry.isDeleted ? 1 : 0,
      'updated_at': entry.updatedAt.toIso8601String(),
    };
  }

  DiaryEntry _entryFromRow(Map<String, Object?> row) {
    final dateStr = row['date']! as String;
    final updatedAtStr = row['updated_at'] as String?;
    return DiaryEntry(
      id: row['id']! as String,
      date: DateTime.parse(dateStr),
      title: row['title']! as String,
      content: row['content']! as String,
      mood: row['mood']! as String,
      location: row['location'] as String?,
      imageUrls: (jsonDecode(row['image_urls']! as String) as List<dynamic>)
          .map((item) => item as String)
          .toList(),
      tags: (jsonDecode(row['tags']! as String) as List<dynamic>)
          .map((item) => item as String)
          .toList(),
      isArchived: (row['is_archived'] as int? ?? 0) == 1,
      isDeleted: (row['is_deleted'] as int? ?? 0) == 1,
      updatedAt: updatedAtStr != null
          ? DateTime.parse(updatedAtStr)
          : DateTime.parse(dateStr),
    );
  }
}
