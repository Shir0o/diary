import 'dart:io';

/// Whether [path] points at a remote image instead of a local attachment file.
bool isRemoteImagePath(String path) =>
    path.startsWith('http://') || path.startsWith('https://');

/// Deletes local attachment files, ignoring remote URLs and missing files.
///
/// Cleanup is best-effort: a file that cannot be deleted must not block the
/// user's save, discard, or deletion action.
Future<void> deleteLocalImageFiles(Iterable<String> paths) async {
  final seen = <String>{};
  for (final path in paths) {
    if (isRemoteImagePath(path) || !seen.add(path)) continue;
    try {
      final file = File(path);
      if (file.existsSync()) file.deleteSync();
    } catch (_) {
      // Best-effort cleanup of local attachments.
    }
  }
}
