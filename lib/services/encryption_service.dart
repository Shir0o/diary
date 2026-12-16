import 'dart:convert';

import 'package:encrypt/encrypt.dart' as enc;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Thrown when secure storage cannot be read or written right now (for
/// example a transient Keystore/Keychain error). The key may still exist, so
/// callers must not create a new one; they should offer a retry instead.
class KeyUnavailableException implements Exception {
  final Object? cause;

  const KeyUnavailableException([this.cause]);

  @override
  String toString() => 'KeyUnavailableException: $cause';
}

/// Thrown when the stored key is gone but an encrypted database still exists.
/// A new key would not open that database, so the app must not create one
/// silently.
class KeyLostException implements Exception {
  const KeyLostException();

  @override
  String toString() => 'KeyLostException';
}

/// Generates and stores the app's 256-bit encryption key in platform secure
/// storage (Android Keystore / iOS Keychain).
class EncryptionKeyService {
  static const String storageKey = 'diary_encryption_key';

  /// `resetOnError` defaults to `true` in flutter_secure_storage 11.x, which
  /// wipes every stored value on any Keystore error. That would silently
  /// replace the database key, so it is turned off here.
  static const FlutterSecureStorage defaultStorage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false, migrateWithBackup: true),
  );

  final FlutterSecureStorage _storage;

  EncryptionKeyService({FlutterSecureStorage? storage})
    : _storage = storage ?? defaultStorage;

  /// Returns the stored key, or creates one when none exists yet.
  ///
  /// Throws [KeyUnavailableException] when secure storage fails, and
  /// [KeyLostException] when no key is stored but [encryptedDatabaseExists]
  /// is true. Neither case creates a key.
  Future<String> getOrCreateKey({bool encryptedDatabaseExists = false}) async {
    final existing = await _read();
    if (existing != null && existing.isNotEmpty) return existing;
    if (encryptedDatabaseExists) throw const KeyLostException();
    return createKey();
  }

  /// Creates a new key, writes it and reads it back before returning it.
  Future<String> createKey() async {
    final key = enc.Key.fromSecureRandom(32).base64;
    try {
      await _storage.write(key: storageKey, value: key);
    } catch (e) {
      throw KeyUnavailableException(e);
    }
    final stored = await _read();
    if (stored != key) {
      throw const KeyUnavailableException('Key read-back did not match.');
    }
    return key;
  }

  Future<String?> _read() async {
    try {
      return await _storage.read(key: storageKey);
    } catch (e) {
      throw KeyUnavailableException(e);
    }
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
