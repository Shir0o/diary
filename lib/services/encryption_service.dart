import 'dart:convert';

import 'package:encrypt/encrypt.dart' as enc;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Generates and stores the app's 256-bit encryption key in platform secure
/// storage (Android Keystore / iOS Keychain).
class EncryptionKeyService {
  static const String storageKey = 'diary_encryption_key';

  final FlutterSecureStorage _storage;

  EncryptionKeyService({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  Future<String> getOrCreateKey() async {
    final existing = await _storage.read(key: storageKey);
    if (existing != null && existing.isNotEmpty) return existing;

    final key = enc.Key.fromSecureRandom(32).base64;
    await _storage.write(key: storageKey, value: key);
    return key;
  }

  Future<void> deleteKey() => _storage.delete(key: storageKey);
}

/// Encrypts Drive backup payloads with AES-256-GCM using the local key.
class BackupCipher {
  static const int _version = 1;
  static const String _algorithm = 'AES-256-GCM';
  static const String _envelopePrefix = 'DIARY_ENCRYPTED_V1:';

  final enc.Key _key;

  BackupCipher(String base64Key) : _key = enc.Key.fromBase64(base64Key);

  String encrypt(String plaintext) {
    final iv = enc.IV.fromSecureRandom(12);
    final encrypted = enc.Encrypter(
      enc.AES(_key, mode: enc.AESMode.gcm),
    ).encrypt(plaintext, iv: iv);
    return '$_envelopePrefix${jsonEncode({'v': _version, 'alg': _algorithm, 'iv': iv.base64, 'data': encrypted.base64})}';
  }

  String decrypt(String payload) {
    if (!isEncryptedPayload(payload)) {
      throw const FormatException('Unsupported backup encryption envelope.');
    }
    final map =
        jsonDecode(payload.trimLeft().substring(_envelopePrefix.length))
            as Map<String, dynamic>;
    if (map['v'] != _version || map['alg'] != _algorithm) {
      throw const FormatException('Unsupported backup encryption envelope.');
    }
    final iv = enc.IV.fromBase64(map['iv'] as String);
    final data = enc.Encrypted.fromBase64(map['data'] as String);
    return enc.Encrypter(
      enc.AES(_key, mode: enc.AESMode.gcm),
    ).decrypt(data, iv: iv);
  }

  /// Reads an encrypted payload, falling back to a legacy plaintext backup.
  String decryptOrLegacy(String payload) {
    if (!isEncryptedPayload(payload)) return payload;
    return decrypt(payload);
  }

  static bool isEncryptedPayload(String payload) {
    final trimmed = payload.trimLeft();
    if (!trimmed.startsWith(_envelopePrefix)) return false;
    try {
      final decoded = jsonDecode(trimmed.substring(_envelopePrefix.length));
      return decoded is Map<String, dynamic> &&
          decoded['v'] == _version &&
          decoded['alg'] == _algorithm &&
          decoded['iv'] is String &&
          decoded['data'] is String;
    } catch (_) {
      return false;
    }
  }
}
