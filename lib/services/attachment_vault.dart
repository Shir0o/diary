import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pointycastle/export.dart';

import 'encryption_service.dart';
import 'voice_recorder.dart';

/// Thrown when an attachment cannot be encrypted or decrypted (wrong key,
/// tampering, or corrupt data).
class AttachmentCipherException implements Exception {
  const AttachmentCipherException();

  @override
  String toString() => 'AttachmentCipherException';
}

/// File-level AES-256-GCM envelope for local attachments.
///
/// The file key is derived from the app's device key with HKDF-SHA256 so the
/// database key is never reused directly for file encryption.
class AttachmentCipher {
  static const String prefix = 'DIARYATTACH1:';
  static const int nonceLength = 12;
  static const int tagLength = 16;

  static final Uint8List prefixBytes = Uint8List.fromList(utf8.encode(prefix));
  static final Random _random = Random.secure();

  final Uint8List _key;

  AttachmentCipher.fromDeviceKey(String base64DeviceKey)
    : _key = _deriveKey(base64DeviceKey);

  static Uint8List _deriveKey(String base64DeviceKey) {
    final Uint8List deviceKey;
    try {
      deviceKey = base64.decode(base64DeviceKey);
    } catch (_) {
      throw const FormatException('Invalid device encryption key.');
    }
    if (deviceKey.length != 32) {
      throw const FormatException('Device encryption key must be 256 bits.');
    }
    final hkdf = HKDFKeyDerivator(SHA256Digest())
      ..init(
        HkdfParameters(
          deviceKey,
          32,
          Uint8List.fromList(utf8.encode('diary-attachments-v1')),
          utf8.encode('diary-attachment-file-key-v1'),
        ),
      );
    final key = Uint8List(32);
    hkdf.deriveKey(null, 0, key, 0);
    return key;
  }

  static bool hasPrefix(List<int> bytes) {
    if (bytes.length < prefixBytes.length) return false;
    for (var i = 0; i < prefixBytes.length; i++) {
      if (bytes[i] != prefixBytes[i]) return false;
    }
    return true;
  }

  static bool isEncryptedPayload(List<int> bytes) =>
      hasPrefix(bytes) &&
      bytes.length >= prefixBytes.length + nonceLength + tagLength;

  Uint8List encrypt(List<int> plaintext) {
    final nonce = Uint8List.fromList(
      List<int>.generate(nonceLength, (_) => _random.nextInt(256)),
    );
    final GCMBlockCipher cipher;
    try {
      cipher = GCMBlockCipher(AESEngine())
        ..init(
          true,
          AEADParameters(KeyParameter(_key), 128, nonce, prefixBytes),
        );
      final body = cipher.process(Uint8List.fromList(plaintext));
      final payload = Uint8List(
        prefixBytes.length + nonce.length + body.length,
      );
      payload.setRange(0, prefixBytes.length, prefixBytes);
      payload.setRange(
        prefixBytes.length,
        prefixBytes.length + nonce.length,
        nonce,
      );
      payload.setRange(prefixBytes.length + nonce.length, payload.length, body);
      return payload;
    } catch (_) {
      throw const AttachmentCipherException();
    }
  }

  Uint8List decrypt(List<int> payload) {
    if (!isEncryptedPayload(payload)) {
      throw const AttachmentCipherException();
    }
    final nonceStart = prefixBytes.length;
    final bodyStart = nonceStart + nonceLength;
    final nonce = Uint8List.fromList(payload.sublist(nonceStart, bodyStart));
    final body = Uint8List.fromList(payload.sublist(bodyStart));
    try {
      final cipher = GCMBlockCipher(AESEngine())
        ..init(
          false,
          AEADParameters(KeyParameter(_key), 128, nonce, prefixBytes),
        );
      return cipher.process(body);
    } catch (_) {
      throw const AttachmentCipherException();
    }
  }
}

/// Encrypts, decrypts, migrates, and temporarily materializes local diary
/// attachments (photos and voice recordings).
class AttachmentVault {
  /// Set once at launch from the device key in secure storage. Tests may set
  /// this directly to avoid platform secure storage.
  static String? configuredKey;

  /// The app-wide vault used by screens and services.
  static final AttachmentVault shared = AttachmentVault();

  final EncryptionKeyService _keyService;
  final Future<Directory> Function() _documentsDirectory;
  final Future<Directory> Function() _temporaryDirectory;
  String? _cachedSource;
  AttachmentCipher? _cachedCipher;

  AttachmentVault({
    EncryptionKeyService? keyService,
    Future<Directory> Function()? documentsDirectory,
    Future<Directory> Function()? temporaryDirectory,
  }) : _keyService = keyService ?? EncryptionKeyService(),
       _documentsDirectory =
           documentsDirectory ?? getApplicationDocumentsDirectory,
       _temporaryDirectory = temporaryDirectory ?? getTemporaryDirectory;

  Future<AttachmentCipher> _cipher() async {
    final source = configuredKey ?? await _keyService.getOrCreateKey();
    if (_cachedCipher == null || _cachedSource != source) {
      _cachedSource = source;
      _cachedCipher = AttachmentCipher.fromDeviceKey(source);
    }
    return _cachedCipher!;
  }

  Future<bool> isEncryptedFile(String path) async {
    final file = File(path);
    if (!file.existsSync()) return false;
    return _hasEncryptedHeaderSync(file);
  }

  /// Returns the plaintext bytes for an encrypted or legacy plaintext file.
  Future<Uint8List> readBytes(String path) async {
    final bytes = File(path).readAsBytesSync();
    if (!AttachmentCipher.isEncryptedPayload(bytes)) return bytes;
    return (await _cipher()).decrypt(bytes);
  }

  /// Writes [plaintext] encrypted to [path], replacing any existing file.
  Future<void> writeEncrypted(String path, List<int> plaintext) async {
    final encrypted = (await _cipher()).encrypt(plaintext);
    _replaceWithBytes(path, encrypted);
  }

  /// Encrypts a plaintext file in place and removes the plaintext original.
  /// Already-encrypted files are left untouched.
  Future<void> encryptFileInPlace(String path) async {
    final file = File(path);
    final bytes = file.readAsBytesSync();
    if (AttachmentCipher.isEncryptedPayload(bytes)) return;
    final encrypted = (await _cipher()).encrypt(bytes);
    _replaceWithBytes(path, encrypted);
  }

  void _replaceWithBytes(String path, List<int> bytes) {
    final target = File(path);
    target.parent.createSync(recursive: true);
    final temp = File('$path.enc.tmp');
    temp.writeAsBytesSync(bytes, flush: true);
    try {
      temp.renameSync(path);
    } catch (_) {
      try {
        if (temp.existsSync()) temp.deleteSync();
      } catch (_) {
        // Best-effort cleanup of the temporary encrypted copy.
      }
      rethrow;
    }
  }

  /// Encrypts legacy plaintext attachments in [directoryNames] under the app
  /// documents directory. Returns how many files were migrated.
  Future<int> migrateLegacyAttachments({
    List<String> directoryNames = const [
      'entry_images',
      recordingsDirectoryName,
    ],
  }) async {
    final documents = await _documentsDirectory();
    var migrated = 0;
    for (final name in directoryNames) {
      final directory = Directory(p.join(documents.path, name));
      if (!await directory.exists()) continue;
      await for (final entity in directory.list(
        recursive: true,
        followLinks: false,
      )) {
        if (entity is! File) continue;
        if (entity.path.endsWith('.enc.tmp')) {
          try {
            await entity.delete();
          } catch (_) {
            // Best-effort cleanup of an interrupted migration.
          }
          continue;
        }
        try {
          if (await isEncryptedFile(entity.path)) continue;
          await encryptFileInPlace(entity.path);
          migrated++;
        } catch (error) {
          debugPrint('Could not encrypt a legacy attachment: $error');
        }
      }
    }
    return migrated;
  }

  bool _hasEncryptedHeaderSync(File file) {
    final handle = file.openSync();
    try {
      final header = handle.readSync(AttachmentCipher.prefixBytes.length);
      return AttachmentCipher.hasPrefix(header);
    } finally {
      handle.closeSync();
    }
  }

  /// Decrypts an encrypted recording to a temporary file for playback.
  /// Legacy plaintext files are returned as-is. Callers delete the temporary
  /// file when playback ends.
  Future<String> materializeForPlayback(
    String path, {
    Directory? targetDirectory,
  }) async {
    final file = File(path);
    if (!_hasEncryptedHeaderSync(file)) return path;
    final bytes = file.readAsBytesSync();
    final plaintext = (await _cipher()).decrypt(bytes);
    final directory =
        targetDirectory ??
        Directory(p.join((await _temporaryDirectory()).path, 'diary_playback'));
    directory.createSync(recursive: true);
    final suffix = Random.secure().nextInt(1 << 32).toRadixString(16);
    final temp = File(
      p.join(
        directory.path,
        '${DateTime.now().microsecondsSinceEpoch}_${suffix}_${p.basename(path)}',
      ),
    );
    temp.writeAsBytesSync(plaintext, flush: true);
    return temp.path;
  }
}
