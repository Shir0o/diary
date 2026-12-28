import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'backup_codec.dart';
import 'encryption_service.dart';

/// Keeps the backup data key, and its wrapped forms, in platform secure
/// storage after setup or restore. The passphrase is never stored.
class BackupKeyStore {
  /// See [EncryptionKeyService.storageKey]: new items use this-device-only
  /// Keychain accessibility; [legacyStorageKey] holds pre-migration items.
  static const String storageKey = 'diary_backup_key_device_only';
  static const String legacyStorageKey = 'diary_backup_key';

  final FlutterSecureStorage _storage;

  BackupKeyStore({FlutterSecureStorage? storage})
    : _storage = storage ?? EncryptionKeyService.defaultStorage;

  /// Returns the stored key, or null when this device has none (backup not
  /// set up here, or the stored value is unreadable). Throws
  /// [KeyUnavailableException] when secure storage fails, so a caller never
  /// mistakes a transient error for "no key".
  Future<BackupKeyMaterial?> read() async {
    final String? value;
    try {
      value = await readMigratingToDeviceOnly(
        _storage,
        key: storageKey,
        legacyKey: legacyStorageKey,
      );
    } catch (e) {
      throw KeyUnavailableException(e);
    }
    if (value == null || value.isEmpty) return null;
    return BackupKeyMaterial.fromStorageString(value);
  }

  /// Writes [material] as one value and reads it back before returning.
  Future<void> write(BackupKeyMaterial material) async {
    final value = material.toStorageString();
    try {
      await _storage.write(key: storageKey, value: value);
      if (await _storage.read(key: storageKey) != value) {
        throw const KeyUnavailableException('Backup key read-back mismatch.');
      }
      await deleteSecureStorageKeyBestEffort(_storage, legacyStorageKey);
    } on KeyUnavailableException {
      rethrow;
    } catch (e) {
      throw KeyUnavailableException(e);
    }
  }

  Future<void> delete() async {
    try {
      await _storage.delete(key: storageKey);
      await _storage.delete(key: legacyStorageKey);
    } catch (e) {
      throw KeyUnavailableException(e);
    }
  }
}
