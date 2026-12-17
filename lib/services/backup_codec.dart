import 'dart:convert';
import 'dart:io' show gzip;
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';
import 'package:unorm_dart/unorm_dart.dart' as unorm;

/// Neither the passphrase nor the recovery code unwrapped the backup key.
class WrongPassphraseException implements Exception {
  const WrongPassphraseException();

  @override
  String toString() => 'WrongPassphraseException';
}

/// The backup was written by a newer app version. Nothing may be uploaded
/// over it.
class UnsupportedBackupFormatException implements Exception {
  final int format;

  const UnsupportedBackupFormatException(this.format);

  @override
  String toString() => 'UnsupportedBackupFormatException: format $format';
}

/// The backup is damaged, tampered with, or uses parameters outside the
/// accepted bounds.
class CorruptBackupException implements Exception {
  final String reason;

  const CorruptBackupException(this.reason);

  @override
  String toString() => 'CorruptBackupException: $reason';
}

/// The backup was made with a different backup key than the one on this
/// device, so the passphrase (or recovery code) must be entered again.
class BackupKeyMismatchException implements Exception {
  const BackupKeyMismatchException();

  @override
  String toString() => 'BackupKeyMismatchException';
}

/// Argon2id parameters for the passphrase key-encryption key.
class KdfParams {
  static const String argon2id = 'argon2id';

  /// OWASP minimum for Argon2id: 19 MiB, 2 passes, 1 lane.
  static const int defaultMemoryKib = 19456;
  static const int defaultIterations = 2;
  static const int defaultParallelism = 1;

  // Bounds a reader accepts. A header outside them is rejected, so a damaged
  // or hostile file can't make the app allocate gigabytes or spin for hours.
  static const int minMemoryKib = 8 * 1024;
  static const int maxMemoryKib = 64 * 1024;
  static const int minIterations = 1;
  static const int maxIterations = 4;
  static const int minParallelism = 1;
  static const int maxParallelism = 4;

  final int memoryKib;
  final int iterations;
  final int parallelism;

  const KdfParams({
    this.memoryKib = defaultMemoryKib,
    this.iterations = defaultIterations,
    this.parallelism = defaultParallelism,
  });

  bool get withinBounds =>
      memoryKib >= minMemoryKib &&
      memoryKib <= maxMemoryKib &&
      iterations >= minIterations &&
      iterations <= maxIterations &&
      parallelism >= minParallelism &&
      parallelism <= maxParallelism;
}

/// The backup data key (BDK) wrapped by one key-encryption key.
class WrappedKey {
  static const String passphraseType = 'passphrase';
  static const String recoveryType = 'recovery';

  final String type;
  final Map<String, Object?> kdf;
  final Uint8List nonce;
  final Uint8List ciphertext;

  const WrappedKey({
    required this.type,
    required this.kdf,
    required this.nonce,
    required this.ciphertext,
  });

  Map<String, Object?> toJson() => {
    'type': type,
    'kdf': kdf,
    'nonce': base64.encode(nonce),
    'ct': base64.encode(ciphertext),
  };

  /// Parses and bounds-checks one slot. Throws [CorruptBackupException].
  static WrappedKey fromJson(Object? json) {
    if (json is! Map<String, Object?>) {
      throw const CorruptBackupException('wrapped key is not an object');
    }
    final type = json['type'];
    final kdf = json['kdf'];
    if (kdf is! Map<String, Object?>) {
      throw const CorruptBackupException('kdf is not an object');
    }
    final salt = _b64(kdf['salt'], 'kdf salt');
    if (salt.length < 16 || salt.length > 64) {
      throw const CorruptBackupException('kdf salt length out of bounds');
    }
    if (type == passphraseType) {
      if (kdf['alg'] != KdfParams.argon2id) {
        throw const CorruptBackupException('unsupported passphrase kdf');
      }
      final params = KdfParams(
        memoryKib: _int(kdf['m_kib'], 'm_kib'),
        iterations: _int(kdf['t'], 't'),
        parallelism: _int(kdf['p'], 'p'),
      );
      if (!params.withinBounds) {
        throw const CorruptBackupException('kdf parameters out of bounds');
      }
    } else if (type == recoveryType) {
      if (kdf['alg'] != BackupCodec.recoveryKdf) {
        throw const CorruptBackupException('unsupported recovery kdf');
      }
    } else {
      throw const CorruptBackupException('unknown wrapped key type');
    }
    final nonce = _b64(json['nonce'], 'nonce');
    final ciphertext = _b64(json['ct'], 'ct');
    if (nonce.length != 12 || ciphertext.length != 32 + 16) {
      throw const CorruptBackupException('wrapped key has the wrong size');
    }
    return WrappedKey(
      type: type as String,
      kdf: Map.unmodifiable(kdf),
      nonce: nonce,
      ciphertext: ciphertext,
    );
  }
}

/// The backup data key plus its wrapped forms. Held in secure storage on
/// each device that has set up or restored the backup; the passphrase and
/// recovery code themselves are never stored.
class BackupKeyMaterial {
  final Uint8List dataKey;
  final List<WrappedKey> wrappedKeys;

  /// Raised each time the passphrase changes, so other devices that hold the
  /// same data key adopt the newer wrapped keys from the backup header.
  final int wrapRevision;

  BackupKeyMaterial({
    required this.dataKey,
    required List<WrappedKey> wrappedKeys,
    required this.wrapRevision,
  }) : wrappedKeys = List.unmodifiable(wrappedKeys) {
    if (dataKey.length != 32) {
      throw ArgumentError('The backup data key must be 32 bytes.');
    }
  }

  String get keyId => base64.encode(BackupCodec.keyIdFor(dataKey));

  /// Identifies this set of wrapped keys, so a passphrase change that has not
  /// been uploaded yet counts as a local change.
  String get wrapDigest => BackupCodec.wrapDigest(wrappedKeys, wrapRevision);

  BackupKeyMaterial withWrappedKeys(List<WrappedKey> keys, int revision) =>
      BackupKeyMaterial(
        dataKey: dataKey,
        wrappedKeys: keys,
        wrapRevision: revision,
      );

  String toStorageString() => jsonEncode({
    'v': 1,
    'bdk': base64.encode(dataKey),
    'wrap_rev': wrapRevision,
    'wrapped_keys': [for (final key in wrappedKeys) key.toJson()],
  });

  /// Returns null when [value] is not stored key material.
  static BackupKeyMaterial? fromStorageString(String value) {
    try {
      final map = jsonDecode(value) as Map<String, Object?>;
      if (map['v'] != 1) return null;
      return BackupKeyMaterial(
        dataKey: base64.decode(map['bdk'] as String),
        wrappedKeys: [
          for (final key in map['wrapped_keys'] as List)
            WrappedKey.fromJson(key),
        ],
        wrapRevision: map['wrap_rev'] as int,
      );
    } catch (_) {
      return null;
    }
  }

  @override
  String toString() => 'BackupKeyMaterial(keyId: $keyId)';
}

/// The parsed, bounds-checked header of a v2 backup.
class BackupHeader {
  final String keyId;
  final int wrapRevision;
  final List<WrappedKey> wrappedKeys;
  final Uint8List fileSalt;
  final int chunkSize;

  /// SHA-256 of every byte from the magic to the end of the header: the AAD
  /// of each payload chunk.
  final Uint8List aad;

  /// Where the first payload chunk starts.
  final int payloadOffset;

  const BackupHeader({
    required this.keyId,
    required this.wrapRevision,
    required this.wrappedKeys,
    required this.fileSalt,
    required this.chunkSize,
    required this.aad,
    required this.payloadOffset,
  });

  String get wrapDigest => BackupCodec.wrapDigest(wrappedKeys, wrapRevision);

  WrappedKey? slot(String type) {
    for (final key in wrappedKeys) {
      if (key.type == type) return key;
    }
    return null;
  }
}

/// A new backup key and the recovery code that also unlocks it. Show the
/// code once, then drop it.
class NewBackupKey {
  final BackupKeyMaterial material;
  final String recoveryCode;

  const NewBackupKey(this.material, this.recoveryCode);
}

/// Drive backup format v2.
///
/// ```
/// magic "DIARYBAK" (8) | format u8 = 2 | header_len u32 BE | header JSON |
/// chunks…
/// ```
/// The payload is gzip(JSONL) encrypted as STREAM-style AES-256-GCM chunks
/// under a per-upload file key, HKDF-SHA256(BDK, file_salt). Chunk i uses the
/// nonce `0x00×7 ‖ u32(i) ‖ last` and the header digest as AAD, so header
/// tampering, truncation, reordering and appended bytes all fail.
class BackupCodec {
  static const List<int> magic = [
    0x44,
    0x49,
    0x41,
    0x52,
    0x59,
    0x42,
    0x41,
    0x4B,
  ];
  static const int format = 2;
  static const int defaultChunkSize = 1024 * 1024;
  static const int minChunkSize = 4 * 1024;
  static const int maxChunkSize = 16 * 1024 * 1024;
  static const int maxHeaderLength = 64 * 1024;
  static const int minPassphraseLength = 12;
  static const String recoveryKdf = 'hkdf-sha256';

  /// How this version normalises a passphrase before Argon2id. Headers without
  /// this marker were written before normalisation (see
  /// [unlockWithPassphrase]).
  static const String passphraseNormalization = 'nfc';

  static const int _tagLength = 16;
  static const int _prefixLength = 8 + 1 + 4;
  static const String _recoveryAlphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';
  static const int _recoveryCodeBytes = 15;

  static final Random _random = Random.secure();

  /// Unicode NFC, so the same passphrase typed with a different keyboard
  /// normalisation derives the same key.
  static String normalizePassphrase(String passphrase) => unorm.nfc(passphrase);

  /// Whether [passphrase] is long enough to protect the backup.
  static bool isAcceptablePassphrase(String passphrase) =>
      normalizePassphrase(passphrase).runes.length >= minPassphraseLength;

  /// Creates a random backup data key, wrapped by [passphrase] and by a new
  /// random recovery code. The KDF runs on a background isolate.
  static Future<NewBackupKey> createKey(
    String passphrase, {
    KdfParams params = const KdfParams(),
  }) => _newKey(passphrase, params: params, wrapRevision: 0);

  /// Creates a new random backup data key and a new recovery code, wrapped
  /// under [newPassphrase]. The old data key is not reused, so the old
  /// passphrase and old recovery code cannot unlock backups uploaded with the
  /// returned material.
  static Future<NewBackupKey> rotateKey(
    BackupKeyMaterial material,
    String newPassphrase, {
    KdfParams params = const KdfParams(),
  }) => _newKey(
    newPassphrase,
    params: params,
    wrapRevision: material.wrapRevision + 1,
  );

  static Future<NewBackupKey> _newKey(
    String passphrase, {
    required KdfParams params,
    required int wrapRevision,
  }) async {
    _checkPassphrase(passphrase);
    final dataKey = _randomBytes(32);
    final codeBytes = _randomBytes(_recoveryCodeBytes);
    final keyId = keyIdFor(dataKey);
    final passphraseSlot = await _wrapWithPassphrase(
      dataKey,
      keyId,
      passphrase,
      params,
    );
    final recoverySlot = _wrapWithRecoveryCode(dataKey, keyId, codeBytes);
    return NewBackupKey(
      BackupKeyMaterial(
        dataKey: dataKey,
        wrappedKeys: [passphraseSlot, recoverySlot],
        wrapRevision: wrapRevision,
      ),
      _formatRecoveryCode(codeBytes),
    );
  }

  /// Re-wraps the same data key under [newPassphrase]. The recovery code
  /// still works, and the old passphrase no longer opens backups uploaded
  /// after the change.
  ///
  /// This does not rotate the data key: anyone who already unwrapped it with
  /// the old passphrase (or kept an old copy of the backup plus that
  /// passphrase) can still decrypt later backups.
  static Future<BackupKeyMaterial> changePassphrase(
    BackupKeyMaterial material,
    String newPassphrase, {
    KdfParams params = const KdfParams(),
  }) async {
    _checkPassphrase(newPassphrase);
    final slot = await _wrapWithPassphrase(
      material.dataKey,
      keyIdFor(material.dataKey),
      newPassphrase,
      params,
    );
    return material.withWrappedKeys([
      slot,
      ...material.wrappedKeys.where(
        (key) => key.type != WrappedKey.passphraseType,
      ),
    ], material.wrapRevision + 1);
  }

  /// Unwraps the data key from [header] with [passphrase].
  /// Throws [WrongPassphraseException].
  static Future<BackupKeyMaterial> unlockWithPassphrase(
    BackupHeader header,
    String passphrase,
  ) async {
    final slot = header.slot(WrappedKey.passphraseType);
    if (slot == null) throw const WrongPassphraseException();
    final kdf = slot.kdf;
    final salt = base64.decode(kdf['salt'] as String);
    final params = KdfParams(
      memoryKib: kdf['m_kib'] as int,
      iterations: kdf['t'] as int,
      parallelism: kdf['p'] as int,
    );
    final candidates = kdf['norm'] == passphraseNormalization
        ? [normalizePassphrase(passphrase)]
        : _legacyPassphraseCandidates(passphrase);
    for (final candidate in candidates) {
      final kek = await deriveArgon2id(utf8.encode(candidate), salt, params);
      try {
        return _unwrap(header, slot, kek);
      } on WrongPassphraseException {
        continue;
      }
    }
    throw const WrongPassphraseException();
  }

  /// Passphrases for headers written before NFC normalisation: the text as
  /// typed first, then its canonical forms, so a passphrase set on another
  /// keyboard still unlocks.
  static List<String> _legacyPassphraseCandidates(String passphrase) {
    final candidates = <String>[];
    for (final candidate in [
      passphrase,
      normalizePassphrase(passphrase),
      unorm.nfd(passphrase),
    ]) {
      if (!candidates.contains(candidate)) candidates.add(candidate);
    }
    return candidates;
  }

  /// Unwraps the data key from [header] with a recovery code. Dashes, spaces
  /// and case are ignored. Throws [WrongPassphraseException].
  static Future<BackupKeyMaterial> unlockWithRecoveryCode(
    BackupHeader header,
    String recoveryCode,
  ) async {
    final slot = header.slot(WrappedKey.recoveryType);
    final codeBytes = parseRecoveryCode(recoveryCode);
    if (slot == null || codeBytes == null) {
      throw const WrongPassphraseException();
    }
    final kek = _recoveryKek(
      codeBytes,
      base64.decode(slot.kdf['salt'] as String),
    );
    return _unwrap(header, slot, kek);
  }

  /// Unlocks a downloaded backup with its passphrase (or, with
  /// [recoveryCode], its recovery code), then decrypts the whole payload
  /// before returning. The payload's AAD covers the header, so wrapped keys
  /// that were tampered with are rejected here instead of being stored and
  /// uploaded later. Throws [WrongPassphraseException] or
  /// [CorruptBackupException].
  static Future<BackupKeyMaterial> unlockAndVerify(
    Uint8List bytes,
    String secret, {
    bool recoveryCode = false,
  }) async {
    final header = readHeader(bytes);
    final material = recoveryCode
        ? await unlockWithRecoveryCode(header, secret)
        : await unlockWithPassphrase(header, secret);
    decodeWithHeader(material, bytes);
    return material;
  }

  /// SHA-256 (hex) over the wrapped keys and their revision.
  static String wrapDigest(List<WrappedKey> keys, int revision) {
    final digest = _sha256(
      Uint8List.fromList(
        utf8.encode(
          jsonEncode({
            'rev': revision,
            'keys': [for (final key in keys) key.toJson()],
          }),
        ),
      ),
    );
    return digest.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  /// Encrypts [jsonl] into a complete v2 backup file.
  static Uint8List encode(
    BackupKeyMaterial material,
    String jsonl, {
    int chunkSize = defaultChunkSize,
  }) {
    if (chunkSize < minChunkSize || chunkSize > maxChunkSize) {
      throw ArgumentError('chunkSize out of bounds');
    }
    final fileSalt = _randomBytes(32);
    final headerBytes = utf8.encode(
      jsonEncode({
        'key_id': material.keyId,
        'wrap_rev': material.wrapRevision,
        'wrapped_keys': [for (final key in material.wrappedKeys) key.toJson()],
        'payload': {
          'file_salt': base64.encode(fileSalt),
          'chunk': chunkSize,
          'compression': 'gzip',
          'content': 'jsonl',
        },
      }),
    );
    final out = BytesBuilder(copy: false)
      ..add(magic)
      ..addByte(format)
      ..add(_u32(headerBytes.length))
      ..add(headerBytes);
    final aad = _sha256(out.toBytes());
    final fileKey = _fileKey(material.dataKey, fileSalt);
    final plaintext = Uint8List.fromList(gzip.encode(utf8.encode(jsonl)));

    var index = 0;
    var offset = 0;
    while (true) {
      final remaining = plaintext.length - offset;
      final last = remaining < chunkSize;
      final end = last ? plaintext.length : offset + chunkSize;
      out.add(
        _gcm(
          true,
          fileKey,
          _chunkNonce(index, last),
          aad,
          Uint8List.sublistView(plaintext, offset, end),
        ),
      );
      if (last) break;
      offset = end;
      index++;
    }
    return out.toBytes();
  }

  /// Parses and bounds-checks the header without decrypting anything.
  static BackupHeader readHeader(Uint8List bytes) {
    if (bytes.length < _prefixLength) {
      throw const CorruptBackupException('file too short');
    }
    for (var i = 0; i < magic.length; i++) {
      if (bytes[i] != magic[i]) {
        throw const CorruptBackupException('not a Diary backup');
      }
    }
    final version = bytes[8];
    if (version > format) throw UnsupportedBackupFormatException(version);
    if (version != format) {
      throw const CorruptBackupException('unknown format');
    }
    final headerLength = ByteData.sublistView(bytes, 9, 13).getUint32(0);
    if (headerLength > maxHeaderLength ||
        bytes.length < _prefixLength + headerLength) {
      throw const CorruptBackupException('header length out of bounds');
    }
    final payloadOffset = _prefixLength + headerLength;
    final Map<String, Object?> json;
    try {
      json =
          jsonDecode(
                utf8.decode(
                  Uint8List.sublistView(bytes, _prefixLength, payloadOffset),
                ),
              )
              as Map<String, Object?>;
    } catch (_) {
      throw const CorruptBackupException('header is not valid JSON');
    }

    final keyId = json['key_id'];
    if (keyId is! String || _b64(keyId, 'key_id').length != 8) {
      throw const CorruptBackupException('bad key_id');
    }
    final wrapRevision = _int(json['wrap_rev'], 'wrap_rev');
    if (wrapRevision < 0) throw const CorruptBackupException('bad wrap_rev');
    final rawKeys = json['wrapped_keys'];
    if (rawKeys is! List || rawKeys.isEmpty || rawKeys.length > 4) {
      throw const CorruptBackupException('bad wrapped_keys');
    }
    final wrappedKeys = [for (final key in rawKeys) WrappedKey.fromJson(key)];
    final payload = json['payload'];
    if (payload is! Map<String, Object?>) {
      throw const CorruptBackupException('payload is not an object');
    }
    final fileSalt = _b64(payload['file_salt'], 'file_salt');
    final chunkSize = _int(payload['chunk'], 'chunk');
    if (fileSalt.length != 32 ||
        chunkSize < minChunkSize ||
        chunkSize > maxChunkSize ||
        payload['compression'] != 'gzip' ||
        payload['content'] != 'jsonl') {
      throw const CorruptBackupException('payload parameters out of bounds');
    }
    return BackupHeader(
      keyId: keyId,
      wrapRevision: wrapRevision,
      wrappedKeys: wrappedKeys,
      fileSalt: fileSalt,
      chunkSize: chunkSize,
      aad: _sha256(Uint8List.sublistView(bytes, 0, payloadOffset)),
      payloadOffset: payloadOffset,
    );
  }

  /// Decrypts a v2 backup with this device's key.
  ///
  /// Throws [BackupKeyMismatchException] when another key made it,
  /// [UnsupportedBackupFormatException] for a newer format, and
  /// [CorruptBackupException] when any byte fails authentication.
  static String decode(BackupKeyMaterial material, Uint8List bytes) =>
      decodeWithHeader(material, bytes).jsonl;

  /// Like [decode], and also returns the header so a caller can adopt newer
  /// wrapped keys.
  static ({BackupHeader header, String jsonl}) decodeWithHeader(
    BackupKeyMaterial material,
    Uint8List bytes,
  ) {
    final header = readHeader(bytes);
    if (header.keyId != material.keyId) {
      throw const BackupKeyMismatchException();
    }
    final fileKey = _fileKey(material.dataKey, header.fileSalt);
    final plaintext = BytesBuilder(copy: false);
    var offset = header.payloadOffset;
    var index = 0;
    try {
      while (true) {
        final remaining = bytes.length - offset;
        if (remaining < _tagLength) {
          throw const CorruptBackupException('missing final chunk');
        }
        // The final chunk always carries fewer than chunkSize plaintext
        // bytes, so a full-size chunk is never the last one.
        final last = remaining < header.chunkSize + _tagLength;
        final length = last ? remaining : header.chunkSize + _tagLength;
        plaintext.add(
          _gcm(
            false,
            fileKey,
            _chunkNonce(index, last),
            header.aad,
            Uint8List.sublistView(bytes, offset, offset + length),
          ),
        );
        if (last) break;
        offset += length;
        index++;
      }
    } on InvalidCipherTextException {
      throw const CorruptBackupException('authentication failed');
    }
    try {
      return (
        header: header,
        jsonl: utf8.decode(gzip.decode(plaintext.toBytes())),
      );
    } on FormatException {
      throw const CorruptBackupException('payload is not gzip JSONL');
    }
  }

  /// MD5 of [bytes] as lowercase hex, to compare with Drive's md5Checksum.
  static String md5Hex(Uint8List bytes) {
    final digest = MD5Digest().process(bytes);
    return digest.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  /// HMAC-SHA256(BDK, "diary key id")[:8]. Identifies the key without
  /// revealing it.
  static Uint8List keyIdFor(Uint8List dataKey) {
    final mac = HMac(SHA256Digest(), 64)..init(KeyParameter(dataKey));
    return Uint8List.sublistView(
      mac.process(Uint8List.fromList(utf8.encode('diary key id'))),
      0,
      8,
    );
  }

  /// Argon2id with the given parameters, on a background isolate.
  static Future<Uint8List> deriveArgon2id(
    List<int> secret,
    List<int> salt,
    KdfParams params,
  ) {
    if (!params.withinBounds) {
      throw ArgumentError('KDF parameters out of bounds');
    }
    final secretBytes = Uint8List.fromList(secret);
    final saltBytes = Uint8List.fromList(salt);
    return Isolate.run(() => argon2idSync(secretBytes, saltBytes, params));
  }

  /// Argon2id on the current isolate. Exposed for the RFC 9106 test vector.
  static Uint8List argon2idSync(
    Uint8List secret,
    Uint8List salt,
    KdfParams params, {
    Uint8List? key,
    Uint8List? associatedData,
  }) {
    final generator = Argon2BytesGenerator()
      ..init(
        Argon2Parameters(
          Argon2Parameters.ARGON2_id,
          salt,
          desiredKeyLength: 32,
          secret: key,
          additional: associatedData,
          iterations: params.iterations,
          memory: params.memoryKib,
          lanes: params.parallelism,
          version: Argon2Parameters.ARGON2_VERSION_13,
        ),
      );
    final out = Uint8List(32);
    generator.deriveKey(secret, 0, out, 0);
    return out;
  }

  /// Decodes a recovery code, or returns null when it isn't one.
  static Uint8List? parseRecoveryCode(String code) {
    final cleaned = code
        .toUpperCase()
        .replaceAll(RegExp(r'[\s-]'), '')
        .replaceAll('O', '0')
        .replaceAll(RegExp('[IL]'), '1');
    if (cleaned.length != _recoveryCodeBytes * 8 ~/ 5) return null;
    final out = BytesBuilder();
    var buffer = 0;
    var bits = 0;
    for (final char in cleaned.split('')) {
      final value = _recoveryAlphabet.indexOf(char);
      if (value < 0) return null;
      buffer = (buffer << 5) | value;
      bits += 5;
      if (bits >= 8) {
        bits -= 8;
        out.addByte((buffer >> bits) & 0xff);
      }
    }
    return out.toBytes();
  }

  static String _formatRecoveryCode(Uint8List bytes) {
    final chars = StringBuffer();
    var buffer = 0;
    var bits = 0;
    for (final byte in bytes) {
      buffer = (buffer << 8) | byte;
      bits += 8;
      while (bits >= 5) {
        bits -= 5;
        chars.write(_recoveryAlphabet[(buffer >> bits) & 0x1f]);
      }
    }
    final text = chars.toString();
    return [
      for (var i = 0; i < text.length; i += 4) text.substring(i, i + 4),
    ].join('-');
  }

  static void _checkPassphrase(String passphrase) {
    if (!isAcceptablePassphrase(passphrase)) {
      throw ArgumentError(
        'The passphrase must have at least $minPassphraseLength characters.',
      );
    }
  }

  static Future<WrappedKey> _wrapWithPassphrase(
    Uint8List dataKey,
    Uint8List keyId,
    String passphrase,
    KdfParams params,
  ) async {
    final salt = _randomBytes(16);
    final kek = await deriveArgon2id(
      utf8.encode(normalizePassphrase(passphrase)),
      salt,
      params,
    );
    return _wrap(dataKey, keyId, kek, WrappedKey.passphraseType, {
      'alg': KdfParams.argon2id,
      'norm': passphraseNormalization,
      'm_kib': params.memoryKib,
      't': params.iterations,
      'p': params.parallelism,
      'salt': base64.encode(salt),
    });
  }

  static WrappedKey _wrapWithRecoveryCode(
    Uint8List dataKey,
    Uint8List keyId,
    Uint8List codeBytes,
  ) {
    // The code is 120 random bits, so a fast KDF is enough.
    final salt = _randomBytes(16);
    return _wrap(
      dataKey,
      keyId,
      _recoveryKek(codeBytes, salt),
      WrappedKey.recoveryType,
      {'alg': recoveryKdf, 'salt': base64.encode(salt)},
    );
  }

  static WrappedKey _wrap(
    Uint8List dataKey,
    Uint8List keyId,
    Uint8List kek,
    String type,
    Map<String, Object?> kdf,
  ) {
    final nonce = _randomBytes(12);
    return WrappedKey(
      type: type,
      kdf: kdf,
      nonce: nonce,
      ciphertext: _gcm(true, kek, nonce, _wrapAad(type, keyId), dataKey),
    );
  }

  static BackupKeyMaterial _unwrap(
    BackupHeader header,
    WrappedKey slot,
    Uint8List kek,
  ) {
    final keyId = base64.decode(header.keyId);
    final Uint8List dataKey;
    try {
      dataKey = _gcm(
        false,
        kek,
        slot.nonce,
        _wrapAad(slot.type, keyId),
        slot.ciphertext,
      );
    } on InvalidCipherTextException {
      throw const WrongPassphraseException();
    }
    if (base64.encode(keyIdFor(dataKey)) != header.keyId) {
      throw const CorruptBackupException('key_id does not match the key');
    }
    return BackupKeyMaterial(
      dataKey: dataKey,
      wrappedKeys: header.wrappedKeys,
      wrapRevision: header.wrapRevision,
    );
  }

  static Uint8List _wrapAad(String type, Uint8List keyId) =>
      Uint8List.fromList([...utf8.encode('diary-v2-wrap:$type'), ...keyId]);

  static Uint8List _recoveryKek(Uint8List codeBytes, Uint8List salt) =>
      _hkdf(codeBytes, salt, 'diary-v2-recovery');

  static Uint8List _fileKey(Uint8List dataKey, Uint8List fileSalt) =>
      _hkdf(dataKey, fileSalt, 'diary-v2-payload');

  static Uint8List _hkdf(Uint8List ikm, Uint8List salt, String info) {
    final hkdf = HKDFKeyDerivator(SHA256Digest())
      ..init(HkdfParameters(ikm, 32, salt, utf8.encode(info)));
    final out = Uint8List(32);
    hkdf.deriveKey(null, 0, out, 0);
    return out;
  }

  static Uint8List _chunkNonce(int index, bool last) {
    final nonce = Uint8List(12);
    ByteData.sublistView(nonce).setUint32(7, index);
    nonce[11] = last ? 1 : 0;
    return nonce;
  }

  static Uint8List _gcm(
    bool encrypt,
    Uint8List key,
    Uint8List nonce,
    Uint8List aad,
    Uint8List input,
  ) {
    final cipher = GCMBlockCipher(AESEngine())
      ..init(encrypt, AEADParameters(KeyParameter(key), 128, nonce, aad));
    return cipher.process(input);
  }

  static Uint8List _sha256(Uint8List bytes) => SHA256Digest().process(bytes);

  static Uint8List _u32(int value) {
    final bytes = Uint8List(4);
    ByteData.sublistView(bytes).setUint32(0, value);
    return bytes;
  }

  static Uint8List _randomBytes(int length) =>
      Uint8List.fromList(List.generate(length, (_) => _random.nextInt(256)));
}

Uint8List _b64(Object? value, String field) {
  if (value is! String) throw CorruptBackupException('$field is missing');
  try {
    return base64.decode(value);
  } on FormatException {
    throw CorruptBackupException('$field is not base64');
  }
}

int _int(Object? value, String field) {
  if (value is! int) throw CorruptBackupException('$field is not an integer');
  return value;
}
