import 'dart:convert';
import 'dart:io';

import 'package:google_sign_in/google_sign_in.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:extension_google_sign_in_as_googleapis_auth/extension_google_sign_in_as_googleapis_auth.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:http/http.dart' as http;

import '../data/diary_entry_store.dart';
import '../data/purged_entry_log.dart';
import '../data/sqlite_diary_entry_store.dart';
import '../models/diary_entry.dart';
import 'encryption_service.dart';

enum SyncOutcome { uploaded, downloaded, alreadyInSync }

class SyncResult {
  final SyncOutcome outcome;
  final DateTime? remoteModified;

  const SyncResult(this.outcome, this.remoteModified);
}

class EtagClient extends http.BaseClient {
  final http.Client _inner;
  final String? _etag;
  String? responseEtag;

  EtagClient(this._inner, [this._etag]);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (_etag != null &&
        (request.method == 'PATCH' || request.method == 'PUT')) {
      request.headers['If-Match'] = _etag;
    }
    final response = await _inner.send(request);
    final captured = response.headers['etag'] ?? response.headers['ETag'];
    if (captured != null) {
      responseEtag = captured;
    }
    return response;
  }
}

class DriveService {
  final http.Client? _testClient;
  final String _prefPrefix;
  final BackupCipher? _cipher;
  static const _backupFileName = 'diary.jsonl';
  static const _legacyBackupFileName = 'diary_backup.db';

  Future<SyncResult>? _inFlight;

  final Future<String> Function()? _tempDatabaseDirectory;

  final GoogleSignInAccount? Function()? _currentUserProvider;

  DriveService(
    GoogleSignIn googleSignIn, {
    GoogleSignInAccount? Function()? currentUserProvider,
    http.Client? testClient,
    String preferencePrefix = '',
    String? encryptionKey,
    Future<String> Function()? tempDatabaseDirectory,
  }) : _currentUserProvider = currentUserProvider,
       _testClient = testClient,
       _prefPrefix = preferencePrefix,
       _tempDatabaseDirectory = tempDatabaseDirectory,
       _cipher = encryptionKey == null ? null : BackupCipher(encryptionKey);

  Future<SyncResult> sync(DiaryEntryStore entryStore) {
    if (_inFlight != null) {
      return _inFlight!;
    }
    _inFlight = _runSyncWithRetry(entryStore).whenComplete(() {
      _inFlight = null;
    });
    return _inFlight!;
  }

  Future<SyncResult> _runSyncWithRetry(DiaryEntryStore entryStore) async {
    int attempts = 0;
    Object? lastError;
    StackTrace? lastStackTrace;
    while (attempts < 3) {
      attempts++;
      try {
        return await _runSync(entryStore);
      } catch (e, stackTrace) {
        lastError = e;
        lastStackTrace = stackTrace;
        if (e is drive.DetailedApiRequestError && e.status == 412) {
          // Conflict / concurrency error: retry
          await Future.delayed(const Duration(milliseconds: 500));
          continue;
        }
        rethrow;
      }
    }
    if (lastError != null) {
      Error.throwWithStackTrace(
        lastError,
        lastStackTrace ?? StackTrace.current,
      );
    }
    throw Exception('Sync failed after retries');
  }

  Future<SyncResult> _runSync(DiaryEntryStore entryStore) async {
    final syncStartTime = DateTime.now().toUtc();
    final rawClient = await _getAuthenticatedClient();
    final prefs = await SharedPreferences.getInstance();
    final lastRemoteEtag = prefs.getString('${_prefPrefix}last_remote_etag');
    final client = EtagClient(rawClient, lastRemoteEtag);
    final driveApi = drive.DriveApi(client);

    final lastSyncedIso = prefs.getString('${_prefPrefix}last_synced_at');
    final lastRemoteVersion = prefs.getString(
      '${_prefPrefix}last_remote_version',
    );
    final backupEncryptionVerified =
        prefs.getBool('${_prefPrefix}backup_encryption_verified') ?? false;
    final needsEncryptionUpgrade = _cipher != null && !backupEncryptionVerified;
    final lastSyncedAt = lastSyncedIso != null
        ? DateTime.parse(lastSyncedIso)
        : DateTime.fromMillisecondsSinceEpoch(0);
    // Entries removed for good on this device; the backup must not restore
    // them. Cleared once an upload without them succeeds.
    final purgedIds = PurgedEntryLog.load(prefs);

    // 1. Fetch remote file metadata
    final query = "name = '$_backupFileName' and trashed = false";
    final fileList = await driveApi.files.list(
      q: query,
      spaces: 'drive',
      $fields: 'files(id,modifiedTime,version)',
    );

    final hasRemote = fileList.files != null && fileList.files!.isNotEmpty;

    // Check for legacy backup files, including strays left next to a current
    // backup, so plaintext copies are removed from Drive.
    final legacyQuery = "name = '$_legacyBackupFileName' and trashed = false";
    final legacyList = await driveApi.files.list(
      q: legacyQuery,
      spaces: 'drive',
      $fields: 'files(id,modifiedTime)',
    );
    final legacyFiles = legacyList.files ?? const <drive.File>[];

    if (!hasRemote) {
      if (legacyFiles.isNotEmpty) {
        // Migration flow: download legacy, load entries, merge with local, save, and upload jsonl
        final legacyFile = legacyFiles.first;
        final legacyFileId = legacyFile.id!;

        final tempDir =
            await (_tempDatabaseDirectory?.call() ??
                sqflite.getDatabasesPath());
        final tempPath = p.join(tempDir, 'temp_import.db');
        final tempFile = File(tempPath);
        if (await tempFile.exists()) {
          await tempFile.delete();
        }

        final List<DiaryEntry> importedEntries;
        try {
          final drive.Media downloadMedia =
              await driveApi.files.get(
                    legacyFileId,
                    downloadOptions: drive.DownloadOptions.fullMedia,
                  )
                  as drive.Media;

          final IOSink sink = tempFile.openWrite();
          try {
            await sink.addStream(downloadMedia.stream);
          } finally {
            await sink.close();
          }

          // Load entries from legacy db
          final tempStore = SqliteDiaryEntryStore(
            databasePath: tempPath,
            databaseFactory: entryStore is SqliteDiaryEntryStore
                ? entryStore.databaseFactory
                : null,
          );
          try {
            importedEntries = await tempStore.loadEntries();
          } finally {
            await tempStore.close();
          }
        } finally {
          for (final suffix in ['', '-wal', '-shm', '-journal']) {
            final file = File('$tempPath$suffix');
            if (await file.exists()) await file.delete();
          }
        }

        // Merge with local
        final localEntries = await entryStore.loadEntries();
        final mergedEntries = DiaryEntryStore.merge(
          localEntries,
          importedEntries,
        );
        await entryStore.saveEntries(mergedEntries);

        // Upload merged entries to new diary.jsonl file
        final result = await _uploadNewFile(client, mergedEntries);
        await _afterUpload(prefs, mergedEntries, purgedIds);
        for (final file in legacyFiles) {
          final id = file.id;
          if (id != null) await driveApi.files.delete(id);
        }

        // Update sync state
        await prefs.setString(
          '${_prefPrefix}last_synced_at',
          syncStartTime.toIso8601String(),
        );
        if (client.responseEtag != null) {
          await prefs.setString(
            '${_prefPrefix}last_remote_etag',
            client.responseEtag!,
          );
        }
        if (result.version != null) {
          await prefs.setString(
            '${_prefPrefix}last_remote_version',
            result.version!,
          );
        }
        return SyncResult(SyncOutcome.uploaded, result.modifiedTime);
      } else {
        // No legacy file, no remote file -> upload local entries
        final localEntries = await entryStore.loadEntries();
        final result = await _uploadNewFile(client, localEntries);
        await _afterUpload(prefs, localEntries, purgedIds);

        await prefs.setString(
          '${_prefPrefix}last_synced_at',
          syncStartTime.toIso8601String(),
        );
        if (client.responseEtag != null) {
          await prefs.setString(
            '${_prefPrefix}last_remote_etag',
            client.responseEtag!,
          );
        }
        if (result.version != null) {
          await prefs.setString(
            '${_prefPrefix}last_remote_version',
            result.version!,
          );
        }
        return SyncResult(SyncOutcome.uploaded, result.modifiedTime);
      }
    }

    final remoteFile = fileList.files!.first;
    final remoteFileId = remoteFile.id!;
    // Remove any stray legacy plaintext backup once diary.jsonl exists.
    for (final file in legacyFiles) {
      final id = file.id;
      if (id != null) await driveApi.files.delete(id);
    }
    final remoteVersion = remoteFile.version;
    final remoteModified = remoteFile.modifiedTime;

    // Fewer local entries than were last uploaded (or no count recorded yet)
    // can mean local data was lost, e.g. by an interrupted migration. Never
    // let such a set replace the backup: download and merge instead.
    final lastRemoteCount = prefs.getInt('${_prefPrefix}last_remote_count');
    final localEntriesBeforeSync = await entryStore.loadEntries();
    final localShrank =
        lastRemoteCount == null ||
        localEntriesBeforeSync.length < lastRemoteCount;

    if (remoteVersion != null &&
        remoteVersion == lastRemoteVersion &&
        !localShrank &&
        !needsEncryptionUpgrade) {
      // Remote unchanged since last sync.
      // Check if we have local changes: entries with updatedAt > lastSyncedAt
      final localEntries = localEntriesBeforeSync;
      final hasLocalChanges = localEntries.any(
        (entry) => entry.updatedAt.isAfter(lastSyncedAt),
      );

      if (!hasLocalChanges) {
        return SyncResult(SyncOutcome.alreadyInSync, remoteModified);
      }

      // Upload local entries (which are already merged since remote has not changed)
      final result = await _uploadWithEtag(
        client,
        remoteFileId,
        lastRemoteEtag ?? '',
        localEntries,
      );
      await _afterUpload(prefs, localEntries, purgedIds);
      await prefs.setString(
        '${_prefPrefix}last_synced_at',
        syncStartTime.toIso8601String(),
      );
      if (client.responseEtag != null) {
        await prefs.setString(
          '${_prefPrefix}last_remote_etag',
          client.responseEtag!,
        );
      }
      if (result.version != null) {
        await prefs.setString(
          '${_prefPrefix}last_remote_version',
          result.version!,
        );
      }
      return SyncResult(SyncOutcome.uploaded, result.modifiedTime);
    }

    // Remote has changed! We must download, merge, write, and upload.
    final remoteMedia =
        await driveApi.files.get(
              remoteFileId,
              downloadOptions: drive.DownloadOptions.fullMedia,
            )
            as drive.Media;

    final rawContent = await utf8.decodeStream(remoteMedia.stream);
    final remoteContent = _cipher?.decryptOrLegacy(rawContent) ?? rawContent;
    var remoteEntries = DiaryEntryStore.fromJSONL(
      remoteContent,
    ).where((entry) => !purgedIds.contains(entry.id)).toList();

    final localEntries = await entryStore.loadEntries();
    if (localShrank) {
      // Entries emptied from the trash also lower the count. Keep them gone
      // instead of restoring them from the backup.
      final localIds = localEntries.map((entry) => entry.id).toSet();
      remoteEntries = remoteEntries
          .where((entry) => !entry.isDeleted || localIds.contains(entry.id))
          .toList();
    }
    final mergedEntries = DiaryEntryStore.merge(localEntries, remoteEntries);

    // Save to local database
    await entryStore.saveEntries(mergedEntries);

    // Upload merged entries back to Drive
    final result = await _uploadWithEtag(
      client,
      remoteFileId,
      client.responseEtag ?? lastRemoteEtag ?? '',
      mergedEntries,
    );
    await _afterUpload(prefs, mergedEntries, purgedIds);

    await prefs.setString(
      '${_prefPrefix}last_synced_at',
      syncStartTime.toIso8601String(),
    );
    if (client.responseEtag != null) {
      await prefs.setString(
        '${_prefPrefix}last_remote_etag',
        client.responseEtag!,
      );
    }
    if (result.version != null) {
      await prefs.setString(
        '${_prefPrefix}last_remote_version',
        result.version!,
      );
    }
    return SyncResult(SyncOutcome.uploaded, result.modifiedTime);
  }

  Future<void> _afterUpload(
    SharedPreferences prefs,
    List<DiaryEntry> entries,
    Set<String> purgedIds,
  ) async {
    await prefs.setInt('${_prefPrefix}last_remote_count', entries.length);
    if (_cipher != null) {
      await prefs.setBool('${_prefPrefix}backup_encryption_verified', true);
    }
    await PurgedEntryLog.clear(prefs, purgedIds);
  }

  String _encodeEntries(List<DiaryEntry> entries) {
    final jsonl = DiaryEntryStore.toJSONL(entries);
    return _cipher?.encrypt(jsonl) ?? jsonl;
  }

  Future<drive.File> _uploadNewFile(
    EtagClient client,
    List<DiaryEntry> entries,
  ) async {
    final driveApi = drive.DriveApi(client);
    final jsonl = _encodeEntries(entries);
    final bytes = utf8.encode(jsonl);
    final media = drive.Media(Stream.value(bytes), bytes.length);
    final driveFile = drive.File()
      ..name = _backupFileName
      ..mimeType = 'text/plain';

    return await driveApi.files.create(driveFile, uploadMedia: media);
  }

  Future<drive.File> _uploadWithEtag(
    EtagClient client,
    String fileId,
    String etag,
    List<DiaryEntry> entries,
  ) async {
    final jsonl = _encodeEntries(entries);
    final bytes = utf8.encode(jsonl);
    final media = drive.Media(Stream.value(bytes), bytes.length);
    final driveFile = drive.File()
      ..name = _backupFileName
      ..mimeType = 'text/plain';

    final updateClient = EtagClient(client._inner, etag);
    final updateDriveApi = drive.DriveApi(updateClient);
    final result = await updateDriveApi.files.update(
      driveFile,
      fileId,
      uploadMedia: media,
    );
    client.responseEtag = updateClient.responseEtag;
    return result;
  }

  /// Deletes both current and legacy backup files from Drive and clears the
  /// local sync state.
  Future<void> deleteRemoteBackup() async {
    final rawClient = await _getAuthenticatedClient();
    final driveApi = drive.DriveApi(rawClient);
    for (final name in [_backupFileName, _legacyBackupFileName]) {
      final fileList = await driveApi.files.list(
        q: "name = '$name' and trashed = false",
        spaces: 'drive',
        $fields: 'files(id)',
      );
      final files = fileList.files ?? const <drive.File>[];
      for (final file in files) {
        final id = file.id;
        if (id != null) {
          await driveApi.files.delete(id);
        }
      }
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('${_prefPrefix}last_synced_at');
    await prefs.remove('${_prefPrefix}last_remote_etag');
    await prefs.remove('${_prefPrefix}last_remote_version');
    await prefs.remove('${_prefPrefix}last_remote_count');
    await prefs.remove('${_prefPrefix}last_sync_at');
    await prefs.remove('${_prefPrefix}backup_encryption_verified');
  }

  Future<http.Client> _getAuthenticatedClient() async {
    if (_testClient != null) {
      return _testClient;
    }
    final currentUser = _currentUserProvider?.call();
    if (currentUser == null) throw Exception('User not authenticated');

    final scopes = [drive.DriveApi.driveFileScope];

    GoogleSignInClientAuthorization? auth = await currentUser
        .authorizationClient
        .authorizationForScopes(scopes);
    auth ??= await currentUser.authorizationClient.authorizeScopes(scopes);
    return auth.authClient(scopes: scopes);
  }
}
