import 'dart:io';

import 'package:diary/services/attachment_cleanup.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('attachment_cleanup');
  });

  tearDown(() async {
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  test(
    'deletes local files and ignores remote URLs and missing files',
    () async {
      final local = File('${tempDir.path}/photo.jpg');
      await local.writeAsBytes([1, 2, 3]);

      await deleteLocalImageFiles([
        local.path,
        'https://example.com/remote.jpg',
        '${tempDir.path}/missing.jpg',
      ]);

      expect(local.existsSync(), isFalse);
      expect(isRemoteImagePath('https://example.com/remote.jpg'), isTrue);
      expect(isRemoteImagePath(local.path), isFalse);
    },
  );
}
