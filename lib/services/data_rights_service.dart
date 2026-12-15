import 'dart:io';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../data/diary_entry_store.dart';
import 'drive_service.dart';

/// Implements user-initiated data export and deletion (privacy rights flows).
class DataRightsService {
  final Future<Directory> Function() _exportDirectory;
  final Future<void> Function(File file) _shareFile;

  DataRightsService({
    Future<Directory> Function()? exportDirectory,
    Future<void> Function(File file)? shareFile,
  }) : _exportDirectory = exportDirectory ?? getTemporaryDirectory,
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

  /// Exports every entry (archived and trashed included) plus local photo
  /// attachments as a zip containing `diary_export.jsonl` and `images/`.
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
      archive.add(ArchiveFile.bytes(name, await imageFile.readAsBytes()));
    }

    final bytes = ZipEncoder().encode(archive);
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }

  Future<void> shareFile(File file) => _shareFile(file);

  Future<void> deleteAllData({
    required DiaryEntryStore store,
    DriveService? driveService,
  }) async {
    // Delete the remote backup first so a failed network call cannot leave a
    // cloud copy behind after local data has already been destroyed.
    if (driveService != null) {
      await driveService.deleteRemoteBackup();
    }

    final entries = await store.loadEntries();
    final localPaths = entries
        .expand((entry) => entry.imageUrls)
        .where(
          (path) => !path.startsWith('http://') && !path.startsWith('https://'),
        )
        .toSet();
    for (final path in localPaths) {
      try {
        final file = File(path);
        if (await file.exists()) await file.delete();
      } catch (_) {
        // Best-effort cleanup of local attachments; entry deletion continues.
      }
    }

    await store.deleteAllEntries();
  }
}
