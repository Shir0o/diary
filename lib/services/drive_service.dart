import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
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
import 'backup_codec.dart';
import 'backup_key_store.dart';
import 'encryption_service.dart';

enum SyncOutcome { uploaded, downloaded, alreadyInSync }

class SyncResult {
  final SyncOutcome outcome;
  final DateTime? remoteModified;

  const SyncResult(this.outcome, this.remoteModified);
}

/// Drive access needs a user tap: the app-data scope hasn't been granted, or
/// one of the scopes was unticked. Auto-sync never prompts.
class DriveAuthorizationRequiredException implements Exception {
  const DriveAuthorizationRequiredException();

  @override
  String toString() => 'DriveAuthorizationRequiredException';
}

/// This device has no backup key: the backup must be set up, or unlocked
/// with the passphrase or recovery code. Nothing is uploaded until then.
class BackupSetupRequiredException implements Exception {
  const BackupSetupRequiredException();

  @override
  String toString() => 'BackupSetupRequiredException';
}

/// An upload could not be verified, so nothing that depends on it (such as
/// deleting an old backup) went ahead.
class BackupVerificationException implements Exception {
  final String reason;

  const BackupVerificationException(this.reason);

  @override
  String toString() => 'BackupVerificationException: $reason';
}

/// A short message for a failed sync. Never includes entry content or keys.
String describeSyncError(Object error) => switch (error) {
  DriveAuthorizationRequiredException() =>
    'Diary needs permission to use Google Drive. Tap Sync now to allow it.',
  BackupSetupRequiredException() =>
    'Backup is paused. Set up your backup passphrase in Settings to sync.',
  BackupKeyMismatchException() =>
    'Your cloud backup uses a different passphrase. Tap Sync now to enter '
        'it.',
  UnsupportedBackupFormatException() =>
    'Your cloud backup was made by a newer version of Diary. Update the app '
        'to sync.',
  CorruptBackupException() || BackupVerificationException() =>
    "Your cloud backup can't be read, so nothing was overwritten. You can "
        'replace it from Settings.',
  KeyUnavailableException() =>
    "Diary can't reach secure storage right now. Please try again.",
  _ => 'Sync failed: Please check your connection and sign-in status.',
};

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

/// Reads entries from a downloaded legacy `diary_backup.db`.
typedef LegacyDatabaseReader =
    Future<List<DiaryEntry>> Function(
      Uint8List bytes,
      DiaryEntryStore entryStore,
    );

/// Backups found in visible My Drive from v0.5.0 and earlier.
class _LegacyBackups {
  final List<DiaryEntry> entries = [];
  final List<String> readableFileIds = [];

  /// v1 files encrypted with another device's key (or damaged). Kept unless
  /// the user replaces the cloud backup.
  final List<String> unreadableFileIds = [];
}

/// Syncs the diary with an encrypted v2 backup in the user's hidden Drive
/// app-data folder, and moves older backups out of visible My Drive.
class DriveService {
  static const backupFileName = 'diary-backup.v2.bin';
  static const legacyBackupFileName = 'diary.jsonl';
  static const legacyDatabaseFileName = 'diary_backup.db';
  static const List<String> scopes = [
    drive.DriveApi.driveFileScope,
    drive.DriveApi.driveAppdataScope,
  ];

  /// Set once the legacy files are merged into a verified v2 backup and
  /// deleted (or, for files this device can't read, left in place).
  static const legacyCleanupDoneKey = 'drive_legacy_cleanup_done';

  /// A v1 backup from another device's key was left in My Drive.
  static const legacyForeignKeptKey = 'drive_legacy_foreign_kept';

  static const _appDataFolder = 'appDataFolder';
  static const _mimeType = 'application/octet-stream';
  static const _uploadFields = 'id,version,modifiedTime,md5Checksum';

  // v2 sync state uses its own keys so v1 state can't leak in.
  static const _syncStateKeys = [
    'v2_last_synced_at',
    'v2_last_remote_etag',
    'v2_last_remote_version',
    'v2_last_remote_count',
    legacyCleanupDoneKey,
    legacyForeignKeptKey,
    'last_synced_at',
    'last_remote_etag',
    'last_remote_version',
    'last_remote_count',
    'last_sync_at',
  ];

  final http.Client? _testClient;
  final String _prefPrefix;
  final BackupCipher? _legacyCipher;
  final BackupKeyStore keyStore;
  final LegacyDatabaseReader _readLegacyDatabase;

  Future<SyncResult>? _inFlight;

  final GoogleSignInAccount? Function()? _currentUserProvider;

  DriveService(
    GoogleSignIn googleSignIn, {
    GoogleSignInAccount? Function()? currentUserProvider,
    http.Client? testClient,
    String preferencePrefix = '',
    String? encryptionKey,
    BackupKeyStore? backupKeyStore,
    LegacyDatabaseReader? legacyDatabaseReader,
  }) : _currentUserProvider = currentUserProvider,
       _testClient = testClient,
       _prefPrefix = preferencePrefix,
       _legacyCipher = encryptionKey == null
           ? null
           : BackupCipher(encryptionKey),
       keyStore = backupKeyStore ?? BackupKeyStore(),
       _readLegacyDatabase = legacyDatabaseReader ?? _readLegacyDatabaseFile;

  String _key(String name) => '$_prefPrefix$name';

  /// Syncs with the cloud backup. With [interactive] false (auto-sync), a
  /// missing Drive grant fails with [DriveAuthorizationRequiredException]
  /// instead of showing a consent screen.
  Future<SyncResult> sync(
    DiaryEntryStore entryStore, {
    bool interactive = false,
  }) {
    return _inFlight ??= _runSyncWithRetry(
      entryStore,
      interactive: interactive,
      replace: false,
    ).whenComplete(() => _inFlight = null);
  }

  /// Uploads this device's entries over a cloud backup it can't read (made
  /// with a lost key or a forgotten passphrase, or damaged). Old v0.5.0
  /// backups this device can't read are deleted, but only after the new
  /// backup is verified. Readable old backups are merged in first.
  Future<SyncResult> replaceCloudBackup(DiaryEntryStore entryStore) async {
    while (_inFlight != null) {
      try {
        await _inFlight;
      } catch (_) {}
    }
    return _inFlight = _runSyncWithRetry(
      entryStore,
      interactive: true,
      replace: true,
    ).whenComplete(() => _inFlight = null);
  }

  /// The header of the v2 backup in Drive, or null when there is none. Used
  /// to unlock an existing backup on a new device.
  Future<BackupHeader?> fetchRemoteHeader() async {
    final api = drive.DriveApi(
      await _getAuthenticatedClient(interactive: true),
    );
    final remote = await _findBackup(api);
    if (remote == null) return null;
    return BackupCodec.readHeader(await _download(api, remote.id!));
  }

  Future<SyncResult> _runSyncWithRetry(
    DiaryEntryStore entryStore, {
    required bool interactive,
    required bool replace,
  }) async {
    int attempts = 0;
    Object? lastError;
    StackTrace? lastStackTrace;
    while (attempts < 3) {
      attempts++;
      try {
        return await _runSync(
          entryStore,
          interactive: interactive,
          replace: replace,
        );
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

  Future<SyncResult> _runSync(
    DiaryEntryStore entryStore, {
    required bool interactive,
    required bool replace,
  }) async {
    final syncStartTime = DateTime.now().toUtc();
    // Without the backup key nothing is uploaded, in any format.
    var material = await keyStore.read();
    if (material == null) throw const BackupSetupRequiredException();

    final rawClient = await _getAuthenticatedClient(interactive: interactive);
    final prefs = await SharedPreferences.getInstance();
    final lastRemoteEtag = prefs.getString(_key('v2_last_remote_etag'));
    final client = EtagClient(rawClient, lastRemoteEtag);
    final driveApi = drive.DriveApi(client);

    final lastSyncedIso = prefs.getString(_key('v2_last_synced_at'));
    final lastRemoteVersion = prefs.getString(_key('v2_last_remote_version'));
    final lastSyncedAt = lastSyncedIso != null
        ? DateTime.parse(lastSyncedIso)
        : DateTime.fromMillisecondsSinceEpoch(0);
    // Entries removed for good on this device; the backup must not restore
    // them. Cleared once an upload without them succeeds.
    final purgedIds = PurgedEntryLog.load(prefs);

    final remote = await _findBackup(driveApi);
    final legacyDone = prefs.getBool(_key(legacyCleanupDoneKey)) ?? false;
    final legacy = replace || !legacyDone
        ? await _readLegacy(driveApi, entryStore)
        : null;

    // Fewer local entries than were last uploaded (or no count recorded yet)
    // can mean local data was lost, e.g. by an interrupted migration. Never
    // let such a set replace the backup: download and merge instead.
    final lastRemoteCount = prefs.getInt(_key('v2_last_remote_count'));
    final localEntries = await entryStore.loadEntries();
    final localShrank =
        lastRemoteCount == null || localEntries.length < lastRemoteCount;

    if (remote != null &&
        !replace &&
        legacy == null &&
        remote.version != null &&
        remote.version == lastRemoteVersion &&
        !localShrank) {
      // Remote unchanged since last sync.
      final hasLocalChanges = localEntries.any(
        (entry) => entry.updatedAt.isAfter(lastSyncedAt),
      );
      if (!hasLocalChanges) {
        return SyncResult(SyncOutcome.alreadyInSync, remote.modifiedTime);
      }
      final result = await _upload(
        client,
        material,
        localEntries,
        fileId: remote.id,
        etag: lastRemoteEtag ?? '',
      );
      await _afterUpload(
        prefs,
        client,
        result,
        localEntries,
        purgedIds,
        syncStartTime,
      );
      return SyncResult(SyncOutcome.uploaded, result.modifiedTime);
    }

    var mergedEntries = localEntries;
    var etag = lastRemoteEtag;
    if (remote != null && !replace) {
      final bytes = await _download(driveApi, remote.id!);
      etag = client.responseEtag ?? lastRemoteEtag;
      // Any failure here (another key, a newer format, damaged bytes) aborts
      // the sync before anything is written, locally or remotely.
      final decoded = BackupCodec.decodeWithHeader(material, bytes);
      material = await _adoptNewerWrappedKeys(material, decoded.header);
      var remoteEntries = DiaryEntryStore.fromJSONL(
        decoded.jsonl,
      ).where((entry) => !purgedIds.contains(entry.id)).toList();
      if (localShrank) {
        // Entries emptied from the trash also lower the count. Keep them gone
        // instead of restoring them from the backup.
        final localIds = localEntries.map((entry) => entry.id).toSet();
        remoteEntries = remoteEntries
            .where((entry) => !entry.isDeleted || localIds.contains(entry.id))
            .toList();
      }
      mergedEntries = DiaryEntryStore.merge(mergedEntries, remoteEntries);
    }
    if (legacy != null) {
      mergedEntries = DiaryEntryStore.merge(
        mergedEntries,
        legacy.entries.where((e) => !purgedIds.contains(e.id)).toList(),
      );
    }

    await entryStore.saveEntries(mergedEntries);

    final result = await _upload(
      client,
      material,
      mergedEntries,
      fileId: remote?.id,
      // Replacing overwrites whatever is there, so it skips If-Match.
      etag: remote == null || replace ? null : etag ?? '',
    );
    await _afterUpload(
      prefs,
      client,
      result,
      mergedEntries,
      purgedIds,
      syncStartTime,
    );

    if (legacy != null) {
      await _cleanUpLegacy(
        driveApi,
        prefs,
        material,
        result.id!,
        legacy,
        purgedIds,
        deleteUnreadable: replace,
      );
    }
    return SyncResult(SyncOutcome.uploaded, result.modifiedTime);
  }

  Future<void> _afterUpload(
    SharedPreferences prefs,
    EtagClient client,
    drive.File result,
    List<DiaryEntry> entries,
    Set<String> purgedIds,
    DateTime syncStartTime,
  ) async {
    await prefs.setInt(_key('v2_last_remote_count'), entries.length);
    await PurgedEntryLog.clear(prefs, purgedIds);
    await prefs.setString(
      _key('v2_last_synced_at'),
      syncStartTime.toIso8601String(),
    );
    if (client.responseEtag != null) {
      await prefs.setString(_key('v2_last_remote_etag'), client.responseEtag!);
    }
    if (result.version != null) {
      await prefs.setString(_key('v2_last_remote_version'), result.version!);
    }
  }

  /// After a passphrase change on another device, the backup header carries
  /// newer wrapped keys. The payload decrypted with our data key, so the
  /// header (bound in as AAD) is authentic.
  Future<BackupKeyMaterial> _adoptNewerWrappedKeys(
    BackupKeyMaterial material,
    BackupHeader header,
  ) async {
    if (header.wrapRevision <= material.wrapRevision) return material;
    final updated = material.withWrappedKeys(
      header.wrappedKeys,
      header.wrapRevision,
    );
    await keyStore.write(updated);
    return updated;
  }

  /// Encrypts, self-checks and uploads [entries], then compares Drive's MD5
  /// with the bytes sent.
  Future<drive.File> _upload(
    EtagClient client,
    BackupKeyMaterial material,
    List<DiaryEntry> entries, {
    String? fileId,
    String? etag,
  }) async {
    final jsonl = DiaryEntryStore.toJSONL(entries);
    final bytes = BackupCodec.encode(material, jsonl);
    if (BackupCodec.decode(material, bytes) != jsonl) {
      throw const BackupVerificationException('local self-check failed');
    }
    final media = drive.Media(
      Stream.value(bytes),
      bytes.length,
      contentType: _mimeType,
    );

    final drive.File result;
    if (fileId == null) {
      result = await drive.DriveApi(client).files.create(
        drive.File()
          ..name = backupFileName
          ..parents = [_appDataFolder]
          ..mimeType = _mimeType,
        uploadMedia: media,
        $fields: _uploadFields,
      );
    } else {
      final updateClient = EtagClient(client._inner, etag);
      result = await drive.DriveApi(updateClient).files.update(
        drive.File()..mimeType = _mimeType,
        fileId,
        uploadMedia: media,
        $fields: _uploadFields,
      );
      client.responseEtag = updateClient.responseEtag;
    }
    if (result.md5Checksum != BackupCodec.md5Hex(bytes)) {
      throw const BackupVerificationException('Drive checksum mismatch');
    }
    return result;
  }

  Future<drive.File?> _findBackup(drive.DriveApi api) async {
    final list = await api.files.list(
      q: "name = '$backupFileName' and trashed = false",
      spaces: _appDataFolder,
      orderBy: 'createdTime',
      $fields: 'files(id,version,modifiedTime)',
    );
    final files = list.files ?? const <drive.File>[];
    return files.isEmpty ? null : files.first;
  }

  Future<Uint8List> _download(drive.DriveApi api, String fileId) async {
    final media =
        await api.files.get(
              fileId,
              downloadOptions: drive.DownloadOptions.fullMedia,
            )
            as drive.Media;
    final builder = BytesBuilder(copy: false);
    await for (final chunk in media.stream) {
      builder.add(chunk);
    }
    return builder.toBytes();
  }

  /// Reads every v0.5.0-and-earlier backup in visible My Drive.
  Future<_LegacyBackups> _readLegacy(
    drive.DriveApi api,
    DiaryEntryStore entryStore,
  ) async {
    final legacy = _LegacyBackups();
    for (final name in [legacyBackupFileName, legacyDatabaseFileName]) {
      final list = await api.files.list(
        q: "name = '$name' and trashed = false",
        spaces: 'drive',
        $fields: 'files(id)',
      );
      for (final file in list.files ?? const <drive.File>[]) {
        final bytes = await _download(api, file.id!);
        final entries = name == legacyDatabaseFileName
            ? await _readLegacyDatabaseSafely(bytes, entryStore)
            : _readLegacyJsonl(bytes);
        if (entries == null) {
          legacy.unreadableFileIds.add(file.id!);
        } else {
          legacy.entries.addAll(entries);
          legacy.readableFileIds.add(file.id!);
        }
      }
    }
    return legacy;
  }

  /// Plaintext JSONL (v0.4.x) or a v1 envelope made with this device's key.
  /// Anything else, including an envelope this key can't open, is unreadable
  /// and is never parsed as plaintext.
  List<DiaryEntry>? _readLegacyJsonl(Uint8List bytes) {
    try {
      final text = utf8.decode(bytes);
      if (text.trimLeft().startsWith(BackupCipher.envelopePrefix)) {
        final cipher = _legacyCipher;
        if (cipher == null) return null;
        return DiaryEntryStore.fromJSONL(cipher.decrypt(text));
      }
      return DiaryEntryStore.fromJSONL(text);
    } catch (_) {
      return null;
    }
  }

  Future<List<DiaryEntry>?> _readLegacyDatabaseSafely(
    Uint8List bytes,
    DiaryEntryStore entryStore,
  ) async {
    try {
      return await _readLegacyDatabase(bytes, entryStore);
    } catch (_) {
      return null;
    }
  }

  static Future<List<DiaryEntry>> _readLegacyDatabaseFile(
    Uint8List bytes,
    DiaryEntryStore entryStore,
  ) async {
    final tempPath = p.join(await sqflite.getDatabasesPath(), 'temp_import.db');
    final tempFile = File(tempPath);
    if (await tempFile.exists()) await tempFile.delete();
    await tempFile.writeAsBytes(bytes, flush: true);
    final tempStore = SqliteDiaryEntryStore(
      databasePath: tempPath,
      databaseFactory: entryStore is SqliteDiaryEntryStore
          ? entryStore.databaseFactory
          : null,
    );
    try {
      return await tempStore.loadEntries();
    } finally {
      await tempStore.close();
      if (await tempFile.exists()) await tempFile.delete();
    }
  }

  /// Deletes the legacy files once the v2 backup is verified: downloaded
  /// again, decrypted, and holding every legacy entry. A failed delete is
  /// retried on the next sync; the merge is idempotent.
  Future<void> _cleanUpLegacy(
    drive.DriveApi api,
    SharedPreferences prefs,
    BackupKeyMaterial material,
    String backupFileId,
    _LegacyBackups legacy,
    Set<String> purgedIds, {
    required bool deleteUnreadable,
  }) async {
    final toDelete = [
      ...legacy.readableFileIds,
      if (deleteUnreadable) ...legacy.unreadableFileIds,
    ];
    if (toDelete.isNotEmpty) {
      final uploaded = DiaryEntryStore.fromJSONL(
        BackupCodec.decode(material, await _download(api, backupFileId)),
      ).map((entry) => entry.id).toSet();
      final required = legacy.entries
          .map((entry) => entry.id)
          .where((id) => !purgedIds.contains(id));
      if (!uploaded.containsAll(required)) {
        throw const BackupVerificationException(
          'the new backup is missing entries from the old one',
        );
      }
    }

    var allDeleted = true;
    for (final id in toDelete) {
      try {
        // Permanent: also drops the old plaintext revisions.
        await api.files.delete(id);
      } on drive.DetailedApiRequestError catch (e) {
        if (e.status == 404) continue;
        allDeleted = false;
        debugPrint('Old Drive backup cleanup deferred (${e.status}).');
      } catch (e) {
        allDeleted = false;
        debugPrint('Old Drive backup cleanup deferred (${e.runtimeType}).');
      }
    }
    if (!allDeleted) return;
    await prefs.setBool(
      _key(legacyForeignKeptKey),
      !deleteUnreadable && legacy.unreadableFileIds.isNotEmpty,
    );
    await prefs.setBool(_key(legacyCleanupDoneKey), true);
  }

  /// Deletes the v2 backup, any legacy backup files, the local sync state
  /// and this device's cached backup key.
  Future<void> deleteRemoteBackup() async {
    final rawClient = await _getAuthenticatedClient(interactive: true);
    final driveApi = drive.DriveApi(rawClient);
    for (final (name, space) in [
      (backupFileName, _appDataFolder),
      (legacyBackupFileName, 'drive'),
      (legacyDatabaseFileName, 'drive'),
    ]) {
      final fileList = await driveApi.files.list(
        q: "name = '$name' and trashed = false",
        spaces: space,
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
    for (final key in _syncStateKeys) {
      await prefs.remove(_key(key));
    }
    await keyStore.delete();
  }

  Future<http.Client> _getAuthenticatedClient({
    required bool interactive,
  }) async {
    if (_testClient != null) {
      return _testClient;
    }
    final currentUser = _currentUserProvider?.call();
    if (currentUser == null) throw Exception('User not authenticated');

    final authorization = currentUser.authorizationClient;
    var auth = await authorization.authorizationForScopes(scopes);
    if (auth == null) {
      if (!interactive) throw const DriveAuthorizationRequiredException();
      await authorization.authorizeScopes(scopes);
      // Granular consent lets the user untick a scope, so check both again.
      auth = await authorization.authorizationForScopes(scopes);
      if (auth == null) throw const DriveAuthorizationRequiredException();
    }
    return auth.authClient(scopes: scopes);
  }
}
