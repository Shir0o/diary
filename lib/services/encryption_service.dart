import 'dart:convert';

import 'package:flutter/foundation.dart';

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
  /// Keychain items are written under a separate account name with the
  /// this-device-only accessibility configured on [defaultStorage]. Existing
  /// installs may still have an item under [legacyStorageKey] (the old default
  /// `WhenUnlocked` accessibility, which device backups could restore on a new
  /// device); [readMigratingToDeviceOnly] moves it safely.
  static const String storageKey = 'diary_encryption_key_device_only';
  static const String legacyStorageKey = 'diary_encryption_key';

  /// flutter_secure_storage 11.2.0 wipes data on Keystore errors unless told
  /// not to:
  /// - `resetOnError` (default `true`) deletes a value it can't decrypt, or
  ///   every value and key when cipher setup fails.
  /// - `migrateOnAlgorithmChange` (default `true`) also runs when cipher setup
  ///   merely throws (BadPadding, InvalidKey, IllegalBlockSize), with no
  ///   algorithm change. It can then drop the wrapped AES key and make a new
  ///   one, so the next read returns null.
  /// Diary has used the default algorithms since the plugin was added, so it
  /// never needs an algorithm migration. Both are off; errors surface instead.
  /// On iOS the Keychain item is device-only, so iCloud and computer backups
  /// cannot restore the database key (or backup key) on another device.
  static const FlutterSecureStorage defaultStorage = FlutterSecureStorage(
    aOptions: AndroidOptions(
      resetOnError: false,
      migrateOnAlgorithmChange: false,
    ),
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.unlocked_this_device,
    ),
  );

  /// Used only by [resetStorage], after the user confirms: lets the plugin
  /// discard a Keystore key it can no longer use.
  static const FlutterSecureStorage resettingStorage = FlutterSecureStorage(
    aOptions: AndroidOptions(
      resetOnError: true,
      migrateOnAlgorithmChange: false,
    ),
  );

  final FlutterSecureStorage _storage;
  final FlutterSecureStorage _resetStorage;

  EncryptionKeyService({
    FlutterSecureStorage? storage,
    FlutterSecureStorage? resetStorage,
  }) : _storage = storage ?? defaultStorage,
       _resetStorage = resetStorage ?? resettingStorage;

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

  /// Clears secure storage, including a Keystore key that can no longer be
  /// used (for example after a device-to-device transfer). Any database
  /// encrypted with the old key must be moved aside first.
  Future<void> resetStorage() async {
    try {
      await _resetStorage.deleteAll();
    } catch (e) {
      throw KeyUnavailableException(e);
    }
  }

  Future<String?> _read() async {
    try {
      return await readMigratingToDeviceOnly(
        _storage,
        key: storageKey,
        legacyKey: legacyStorageKey,
      );
    } catch (e) {
      throw KeyUnavailableException(e);
    }
  }

  Future<void> deleteKey() async {
    await _storage.delete(key: storageKey);
    await _storage.delete(key: legacyStorageKey);
  }
}

/// Reads [key], moving a value stored under [legacyKey] to the new
/// this-device-only item without orphaning an encrypted database.
///
/// The new item is written and read back first; only after it matches is the
/// legacy item deleted. If writing fails, the legacy value is still returned
/// and stays in place for a later retry.
Future<String?> readMigratingToDeviceOnly(
  FlutterSecureStorage storage, {
  required String key,
  required String legacyKey,
}) async {
  final current = await storage.read(key: key);
  if (current != null && current.isNotEmpty) {
    await deleteSecureStorageKeyBestEffort(storage, legacyKey);
    return current;
  }
  final legacy = await storage.read(key: legacyKey);
  if (legacy == null || legacy.isEmpty) return current;
  try {
    await storage.write(key: key, value: legacy);
    final stored = await storage.read(key: key);
    if (stored == legacy) {
      await deleteSecureStorageKeyBestEffort(storage, legacyKey);
    } else {
      await deleteSecureStorageKeyBestEffort(storage, key);
    }
  } catch (error) {
    debugPrint('Could not migrate secure storage item: $error');
  }
  return legacy;
}

/// Deletes a secure-storage item without failing the caller on error.
Future<void> deleteSecureStorageKeyBestEffort(
  FlutterSecureStorage storage,
  String key,
) async {
  try {
    await storage.delete(key: key);
  } catch (error) {
    debugPrint('Could not delete legacy secure storage item: $error');
  }
}

/// The v0.5.0 (v1) Drive backup envelope: AES-256-GCM with the device key.
/// Kept so a v1 backup made on this device can still be restored; new
/// backups use the v2 format in `backup_codec.dart`.
class BackupCipher {
  static const int _version = 1;
  static const String _algorithm = 'AES-256-GCM';
  static const String envelopePrefix = 'DIARY_ENCRYPTED_V1:';

  final enc.Key _key;

  BackupCipher(String base64Key) : _key = enc.Key.fromBase64(base64Key);

  String encrypt(String plaintext) {
    final iv = enc.IV.fromSecureRandom(12);
    final encrypted = enc.Encrypter(
      enc.AES(_key, mode: enc.AESMode.gcm),
    ).encrypt(plaintext, iv: iv);
    return '$envelopePrefix${jsonEncode({'v': _version, 'alg': _algorithm, 'iv': iv.base64, 'data': encrypted.base64})}';
  }

  String decrypt(String payload) {
    if (!isEncryptedPayload(payload)) {
      throw const FormatException('Unsupported backup encryption envelope.');
    }
    final map =
        jsonDecode(payload.trimLeft().substring(envelopePrefix.length))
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
    if (!trimmed.startsWith(envelopePrefix)) return false;
    try {
      final decoded = jsonDecode(trimmed.substring(envelopePrefix.length));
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
