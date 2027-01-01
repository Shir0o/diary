import 'dart:io';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/diary_entry_store.dart';
import '../data/purged_entry_log.dart';
import '../data/sqlite_diary_entry_store.dart';
import '../models/diary_entry.dart';
import 'attachment_cleanup.dart';
import 'attachment_vault.dart';
import 'backup_key_store.dart';
import 'drive_service.dart';
import 'voice_recorder.dart';

/// The remote Drive backup could not be deleted (for example offline or a
/// revoked grant), so local data has not been touched yet.
class RemoteBackupDeleteException implements Exception {
  final Object cause;

  const RemoteBackupDeleteException(this.cause);

  @override
  String toString() => 'RemoteBackupDeleteException: $cause';
}

/// Implements user-initiated data export and deletion (privacy rights flows).
class DataRightsService {
  static const _localStatePreferenceKeys = [
    'user_name',
    'auto_sync',
    'last_sync_at',
    'last_synced_at',
    'last_remote_etag',
    'last_remote_version',
    'last_remote_count',
    'backup_encryption_verified',
    PurgedEntryLog.prefsKey,
  ];

  final Future<Directory> Function() _exportDirectory;
  final Future<void> Function(File file) _shareFile;
  final Future<Directory> Function()? _documentsDirectory;
  final Future<Directory> Function()? _databasesDirectory;
  final BackupKeyStore _backupKeyStore;
  final AttachmentVault _attachmentVault;

  DataRightsService({
    Future<Directory> Function()? exportDirectory,
    Future<void> Function(File file)? shareFile,
    Future<Directory> Function()? documentsDirectory,
    Future<Directory> Function()? databasesDirectory,
    BackupKeyStore? backupKeyStore,
    AttachmentVault? attachmentVault,
  }) : _exportDirectory = exportDirectory ?? getTemporaryDirectory,
       _backupKeyStore = backupKeyStore ?? BackupKeyStore(),
       _documentsDirectory = documentsDirectory,
       _databasesDirectory = databasesDirectory,
       _attachmentVault = attachmentVault ?? AttachmentVault.shared,
       _shareFile =
           shareFile ??
           ((file) async {
             await SharePlus.instance.share(
               ShareParams(
                 files: [XFile(file.path)],
                 subject: 'Diary data export',
                 text: 'Your Diary data export.',
               ),
             );
           });

  /// Exports every entry (archived and trashed included) plus local photos and
  /// voice recordings as a zip containing `diary_export.jsonl`, `images/` and
  /// `recordings/`.
  Future<File> exportEntries(DiaryEntryStore store) async {
    final entries = await store.loadEntries();
    final directory = await _exportDirectory();
    if (!await directory.exists()) await directory.create(recursive: true);
    await for (final entity in directory.list()) {
      if (entity is File &&
          p.basename(entity.path).startsWith('diary_export_') &&
          entity.path.endsWith('.zip')) {
        try {
          await entity.delete();
        } catch (_) {
          // Best-effort cleanup of previous plaintext exports.
        }
      }
    }

    final stamp = DateTime.now().toUtc().toIso8601String().replaceAll(
      RegExp(r'[:.]'),
      '-',
    );
    final file = File(p.join(directory.path, 'diary_export_$stamp.zip'));

    final archive = Archive()
      ..add(
        ArchiveFile.string(
          'diary_export.jsonl',
          DiaryEntryStore.toJSONL(entries),
        ),
      );

    var imageIndex = 0;
    final seenPaths = <String>{};
    for (final path in entries.expand((entry) => entry.imageUrls)) {
      if (path.startsWith('http://') || path.startsWith('https://')) continue;
      if (!seenPaths.add(path)) continue;
      final imageFile = File(path);
      if (!await imageFile.exists()) continue;
      final name = 'images/${imageIndex++}_${p.basename(path)}';
      archive.add(
        ArchiveFile.bytes(name, await _attachmentVault.readBytes(path)),
      );
    }

    var recordingIndex = 0;
    for (final path in entries.expand(_recordingPaths).toSet()) {
      final recording = File(path);
      if (!await recording.exists()) continue;
      final name = 'recordings/${recordingIndex++}_${p.basename(path)}';
      archive.add(
        ArchiveFile.bytes(name, await _attachmentVault.readBytes(path)),
      );
    }

    final bytes = ZipEncoder().encode(archive);
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }

  Iterable<String> _recordingPaths(DiaryEntry entry) =>
      entry.recordings.map((recording) => recording.path);

  /// Shares the plaintext export, then deletes the temporary ZIP.
  Future<void> shareFile(File file) async {
    try {
      await _shareFile(file);
    } finally {
      try {
        if (await file.exists()) await file.delete();
      } catch (_) {
        // Best-effort cleanup of the plaintext export.
      }
    }
  }

  Future<void> deleteAllData({
    required DiaryEntryStore store,
    DriveService? driveService,
    bool deleteRemote = true,
  }) async {
    // Delete the remote backup first so a failed network call cannot leave a
    // cloud copy behind after local data has already been destroyed. Callers
    // can opt out only after explicitly warning that the cloud copy remains.
    if (driveService != null && deleteRemote) {
      try {
        await driveService.deleteRemoteBackup();
      } catch (error) {
        throw RemoteBackupDeleteException(error);
      }
    }

    final entries = await store.loadEntries();
    final localPaths = entries
        .expand((entry) => [...entry.imageUrls, ..._recordingPaths(entry)])
        .where((path) => !isRemoteImagePath(path))
        .toSet();
    await deleteLocalImageFiles(localPaths);

    await store.deleteAllEntries();
    await _deleteDatabaseLeftovers();
    await _deleteAttachmentDirectoryContents();
    await _deleteTemporaryFileLeftovers();

    final prefs = await SharedPreferences.getInstance();
    for (final key in {
      ..._localStatePreferenceKeys,
      ...DriveService.localSyncStateKeys,
    }) {
      await prefs.remove(key);
    }
    // Always, signed in or not: the cached backup key is local data. A cloud
    // backup left behind while signed out needs its passphrase again.
    await _backupKeyStore.delete();
  }

  Future<void> _deleteDatabaseLeftovers() async {
    try {
      final directory =
          await _databasesDirectory?.call() ??
          Directory(
            p.dirname(await SqliteDiaryEntryStore.defaultDatabasePath()),
          );
      if (!await directory.exists()) return;
      final leftoverPattern = RegExp(
        r'\.(?:unreadable-.*|plain\.bak|migrating)(?:-wal|-shm|-journal)?$',
      );
      await for (final entity in directory.list(followLinks: false)) {
        if (entity is! File) continue;
        if (!leftoverPattern.hasMatch(p.basename(entity.path))) continue;
        try {
          await entity.delete();
        } catch (_) {
          // Best-effort cleanup of leftover database copies.
        }
      }
    } catch (_) {
      // The databases directory is unavailable in some environments.
    }
  }

  /// Best-effort, non-throwing cleanup of stale plaintext export ZIPs and
  /// temporary import databases left behind by earlier launches.
  Future<void> cleanupStaleTemporaryFiles() => _deleteTemporaryFileLeftovers();

  Future<void> _deleteTemporaryFileLeftovers() async {
    final directories = <Directory>[];
    try {
      directories.add(await getTemporaryDirectory());
    } catch (_) {
      // The temporary directory is unavailable in some environments.
    }
    try {
      final exportDirectory = await _exportDirectory();
      if (!directories.any((dir) => p.equals(dir.path, exportDirectory.path))) {
        directories.add(exportDirectory);
      }
    } catch (_) {
      // The export directory is unavailable in some environments.
    }
    for (final directory in directories) {
      try {
        if (!await directory.exists()) continue;
        await for (final entity in directory.list(followLinks: false)) {
          if (entity is! File) continue;
          final name = p.basename(entity.path);
          final isExport =
              name.startsWith('diary_export_') && name.endsWith('.zip');
          final isTempImport =
              name.startsWith('temp_import') &&
              (name.endsWith('.db') ||
                  name.endsWith('.db-wal') ||
                  name.endsWith('.db-shm') ||
                  name.endsWith('.db-journal'));
          if (!isExport && !isTempImport) continue;
          try {
            await entity.delete();
          } catch (_) {
            // Best-effort cleanup of temporary personal data.
          }
        }
      } catch (_) {
        // Best-effort sweep of the temporary directory.
      }
      try {
        final playback = Directory(p.join(directory.path, 'diary_playback'));
        if (await playback.exists()) await playback.delete(recursive: true);
      } catch (_) {
        // Best-effort cleanup of decrypted playback copies.
      }
    }
  }

  Future<void> _deleteAttachmentDirectoryContents() async {
    for (final name in ['entry_images', recordingsDirectoryName]) {
      await _deleteDirectoryContents(name);
    }
  }

  Future<void> _deleteDirectoryContents(String name) async {
    try {
      final documents =
          await _documentsDirectory?.call() ??
          await getApplicationDocumentsDirectory();
      final directory = Directory(p.join(documents.path, name));
      if (!await directory.exists()) return;
      await for (final entity in directory.list(
        recursive: true,
        followLinks: false,
      )) {
        if (entity is File) {
          try {
            await entity.delete();
          } catch (_) {
            // Best-effort cleanup of orphaned attachments.
          }
        }
      }
    } catch (_) {
      // The attachments directory is unavailable in some environments.
    }
  }
}
