import 'dart:convert';
import 'dart:typed_data';

import 'package:diary/services/backup_codec.dart';
import 'package:diary/services/backup_key_store.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// A backup key store held in memory, one per simulated device.
class InMemoryBackupKeyStore extends BackupKeyStore {
  BackupKeyMaterial? material;

  InMemoryBackupKeyStore([this.material]);

  @override
  Future<BackupKeyMaterial?> read() async => material;

  @override
  Future<void> write(BackupKeyMaterial value) async => material = value;

  @override
  Future<void> delete() async => material = null;
}

class FakeDriveFile {
  final String id;
  final String name;
  final String space;
  final DateTime createdTime;
  Uint8List bytes;
  int version = 1;
  DateTime modifiedTime;

  FakeDriveFile({
    required this.id,
    required this.name,
    required this.space,
    required this.bytes,
    required this.createdTime,
  }) : modifiedTime = createdTime;

  String get etag => 'etag-$id-$version';

  String get text => utf8.decode(bytes);
}

/// An in-memory Google Drive v3 that understands the calls DriveService
/// makes: list by name and space, media download, multipart create and
/// update (with If-Match), and delete.
class FakeDrive {
  final Map<String, FakeDriveFile> files = {};
  final List<String> requests = [];
  int _nextId = 0;
  int _clock = 0;

  /// Failures injected into the next matching calls.
  int fail412Count = 0;
  int failDeleteCount = 0;
  bool wrongMd5 = false;

  /// Lets a test change, or fail, a media download.
  Uint8List Function(FakeDriveFile file, Uint8List bytes)? onDownload;

  late final http.Client client = MockClient(_handle);

  FakeDriveFile add(
    String name,
    List<int> bytes, {
    String space = 'drive',
    DateTime? createdTime,
  }) {
    final file = FakeDriveFile(
      id: 'file-${_nextId++}',
      name: name,
      space: space,
      bytes: Uint8List.fromList(bytes),
      createdTime: createdTime ?? _tick(),
    );
    files[file.id] = file;
    return file;
  }

  Iterable<FakeDriveFile> named(String name, {String? space}) => files.values
      .where((f) => f.name == name && (space == null || f.space == space));

  FakeDriveFile? single(String name, {String? space}) {
    final matches = named(name, space: space).toList();
    return matches.isEmpty ? null : matches.single;
  }

  DateTime _tick() => DateTime.utc(2026, 1, 1).add(Duration(seconds: _clock++));

  Future<http.Response> _handle(http.Request request) async {
    final uri = request.url;
    final path = uri.path;
    final method = request.method;
    requests.add('$method $path ${uri.query}');

    if (method == 'GET' && path == '/drive/v3/files') {
      final q = uri.queryParameters['q'] ?? '';
      final space = uri.queryParameters['spaces'] ?? 'drive';
      final name = RegExp(r"name = '([^']+)'").firstMatch(q)?.group(1);
      final matches =
          files.values
              .where(
                (f) => f.space == space && (name == null || f.name == name),
              )
              .toList()
            ..sort((a, b) => a.createdTime.compareTo(b.createdTime));
      return _json({
        'files': [for (final f in matches) _meta(f)],
      });
    }

    final fileMatch = RegExp(
      r'^(/upload)?/drive/v3/files/([^/]+)$',
    ).firstMatch(path);

    if (method == 'GET' && fileMatch != null) {
      final file = files[fileMatch.group(2)];
      if (file == null) return http.Response('Not Found', 404);
      final bytes = onDownload?.call(file, file.bytes) ?? file.bytes;
      return http.Response.bytes(
        bytes,
        200,
        headers: {
          'content-type': 'application/octet-stream',
          'etag': file.etag,
        },
      );
    }

    if (method == 'POST' && path == '/upload/drive/v3/files') {
      final (metadata, media) = _parseMultipart(request.body);
      final parents = (metadata['parents'] as List?)?.cast<String>() ?? [];
      final file = add(
        metadata['name'] as String,
        media,
        space: parents.contains('appDataFolder') ? 'appDataFolder' : 'drive',
      );
      return _json(_meta(file), etag: file.etag);
    }

    if (method == 'PATCH' && fileMatch != null) {
      final file = files[fileMatch.group(2)];
      if (file == null) return http.Response('Not Found', 404);
      if (fail412Count > 0) {
        fail412Count--;
        return http.Response('Precondition Failed', 412);
      }
      final ifMatch = request.headers['If-Match'];
      if (ifMatch != null && ifMatch.isNotEmpty && ifMatch != file.etag) {
        return http.Response('Precondition Failed', 412);
      }
      file
        ..bytes = _parseMultipart(request.body).$2
        ..version += 1
        ..modifiedTime = _tick();
      return _json(_meta(file), etag: file.etag);
    }

    if (method == 'DELETE' && fileMatch != null) {
      if (failDeleteCount > 0) {
        failDeleteCount--;
        return http.Response('Server error', 500);
      }
      final removed = files.remove(fileMatch.group(2));
      return http.Response('', removed == null ? 404 : 204);
    }

    return http.Response('Not Found', 404);
  }

  Map<String, Object?> _meta(FakeDriveFile file) => {
    'id': file.id,
    'name': file.name,
    'version': '${file.version}',
    'modifiedTime': file.modifiedTime.toIso8601String(),
    'md5Checksum': wrongMd5
        ? '00000000000000000000000000000000'
        : BackupCodec.md5Hex(file.bytes),
  };

  http.Response _json(Object body, {String? etag}) => http.Response(
    jsonEncode(body),
    200,
    headers: {'content-type': 'application/json; charset=utf-8', 'etag': ?etag},
  );

  /// googleapis sends `--boundary`, a JSON part, then a base64 media part.
  static (Map<String, dynamic>, Uint8List) _parseMultipart(String body) {
    final parts = body
        .split('--314159265358979323846')
        .where((part) => part.contains('\r\n\r\n'))
        .toList();
    String content(String part) =>
        part.substring(part.indexOf('\r\n\r\n') + 4).trim();
    final metadata = jsonDecode(content(parts[0])) as Map<String, dynamic>;
    final media = base64.decode(content(parts[1]));
    return (metadata, media);
  }
}
