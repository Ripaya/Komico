import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Native Dart Ed25519 signer + AES-256-GCM recovery vault crypto (Section 9.2).
/// - Private keys stay inside Android Keystore / iOS Keychain via FlutterSecureStorage.
/// - Recovery copy encrypted with AES-256-GCM using PBKDF2-HMAC-SHA256 (250,000 iterations).
/// - Canonical payload formats match `edge-python/src/entry.py` byte-for-byte.
class Ed25519Signer {
  static const _privKeyStorageKey = 'komara_ed25519_priv_seed_b64';
  static const _pubKeyStorageKey = 'komara_ed25519_pub_b64';
  static const int pbkdf2Iterations = 250000;

  final Ed25519 _ed25519 = Ed25519();
  final AesGcm _aesGcm = AesGcm.with256bits();
  final FlutterSecureStorage? _secureStorage;

  SimpleKeyPair? _inMemoryKeyPair;

  Ed25519Signer({FlutterSecureStorage? secureStorage}) : _secureStorage = secureStorage;

  /// Generates a fresh Ed25519 keypair and persists the 32-byte seed in secure storage.
  Future<({String publicKeyBase64, SimpleKeyPair keyPair})> generateAndStoreKeyPair() async {
    final keyPair = await _ed25519.newKeyPair();
    final seed = await keyPair.extractPrivateKeyBytes();
    final pub = await keyPair.extractPublicKey();
    final pubB64 = base64Encode(pub.bytes);

    _inMemoryKeyPair = keyPair;
    if (_secureStorage != null) {
      await _secureStorage.write(key: _privKeyStorageKey, value: base64Encode(seed));
      await _secureStorage.write(key: _pubKeyStorageKey, value: pubB64);
    }
    return (publicKeyBase64: pubB64, keyPair: keyPair);
  }

  Future<SimpleKeyPair?> loadKeyPair() async {
    if (_inMemoryKeyPair != null) return _inMemoryKeyPair;
    if (_secureStorage == null) return null;
    final seedB64 = await _secureStorage.read(key: _privKeyStorageKey);
    if (seedB64 == null || seedB64.isEmpty) return null;
    final seed = base64Decode(seedB64);
    _inMemoryKeyPair = await _ed25519.newKeyPairFromSeed(seed);
    return _inMemoryKeyPair;
  }

  Future<String?> getPublicKeyBase64() async {
    final kp = await loadKeyPair();
    if (kp == null) return null;
    final pub = await kp.extractPublicKey();
    return base64Encode(pub.bytes);
  }

  /// Signs canonical UTF-8 payload bytes using Ed25519 and returns base64 signature.
  Future<String> signBytes(List<int> message) async {
    final kp = await loadKeyPair() ?? (await generateAndStoreKeyPair()).keyPair;
    final sig = await _ed25519.sign(message, keyPair: kp);
    return base64Encode(sig.bytes);
  }

  /// Verifies an Ed25519 base64 signature against a raw 32-byte base64 public key.
  Future<bool> verifyBytes({
    required String publicKeyBase64,
    required List<int> message,
    required String signatureBase64,
  }) async {
    try {
      final pubBytes = base64Decode(publicKeyBase64);
      final sigBytes = base64Decode(signatureBase64);
      if (pubBytes.length != 32 || sigBytes.length != 64) return false;
      final pubKey = SimplePublicKey(pubBytes, type: KeyPairType.ed25519);
      return await _ed25519.verify(
        message,
        signature: Signature(sigBytes, publicKey: pubKey),
      );
    } catch (_) {
      return false;
    }
  }

  /// Encrypts the 32-byte Ed25519 seed for GitHub Gist recovery using AES-256-GCM
  /// + PBKDF2-HMAC-SHA256 (250,000 iterations by default).
  Future<Map<String, dynamic>> encryptRecoveryKey({
    required String passphrase,
    int iterations = pbkdf2Iterations,
  }) async {
    final kp = await loadKeyPair() ?? (await generateAndStoreKeyPair()).keyPair;
    final seed = await kp.extractPrivateKeyBytes();
    final salt = SecretKeyData.random(length: 16).bytes;
    final nonce = _aesGcm.newNonce();

    final pbkdf2 = Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: iterations,
      bits: 256,
    );
    final derivedKey = await pbkdf2.deriveKeyFromPassword(
      password: passphrase,
      nonce: salt,
    );
    final box = await _aesGcm.encrypt(seed, secretKey: derivedKey, nonce: nonce);

    return {
      'kdf': 'PBKDF2-HMAC-SHA256',
      'iterations': iterations,
      'cipher': 'AES-256-GCM',
      'salt': base64Encode(salt),
      'nonce': base64Encode(box.nonce),
      'ciphertext': base64Encode(box.cipherText),
      'mac': base64Encode(box.mac.bytes),
    };
  }

  /// Decrypts a recovery blob from `komara_social_vault.json` and restores the Ed25519 keypair.
  Future<SimpleKeyPair> decryptRecoveryKey({
    required Map<String, dynamic> blob,
    required String passphrase,
  }) async {
    final iterations = (blob['iterations'] as num?)?.toInt() ?? pbkdf2Iterations;
    final salt = base64Decode(blob['salt'] as String);
    final nonce = base64Decode(blob['nonce'] as String);
    final cipherText = base64Decode(blob['ciphertext'] as String);
    final macBytes = base64Decode(blob['mac'] as String);

    final pbkdf2 = Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: iterations,
      bits: 256,
    );
    final derivedKey = await pbkdf2.deriveKeyFromPassword(
      password: passphrase,
      nonce: salt,
    );
    final seed = await _aesGcm.decrypt(
      SecretBox(cipherText, nonce: nonce, mac: Mac(macBytes)),
      secretKey: derivedKey,
    );
    final restored = await _ed25519.newKeyPairFromSeed(Uint8List.fromList(seed));
    _inMemoryKeyPair = restored;
    if (_secureStorage != null) {
      final pub = await restored.extractPublicKey();
      await _secureStorage.write(key: _privKeyStorageKey, value: base64Encode(seed));
      await _secureStorage.write(key: _pubKeyStorageKey, value: base64Encode(pub.bytes));
    }
    return restored;
  }

  // Canonical signing payloads matching edge-python/src/entry.py
  static List<int> commentPayload({
    required String handle,
    required String workKey,
    required double? unitNum,
    required String body,
    required int timestampSec,
  }) {
    final unitStr = unitNum == null
        ? ''
        : (unitNum == unitNum.truncateToDouble() ? unitNum.toInt().toString() : unitNum.toString());
    return utf8.encode('$handle|$workKey|$unitStr|$body|$timestampSec');
  }

  static List<int> likePayload({
    required String handle,
    required String targetId,
    required int timestampSec,
  }) =>
      utf8.encode('$handle|like|$targetId|$timestampSec');

  static List<int> registerPayload({
    required String handle,
    required String pubKeyB64,
    required String gistId,
    required int timestampSec,
  }) =>
      utf8.encode('$handle|register|$pubKeyB64|$gistId|$timestampSec');

  static List<int> stackPayload({
    required String handle,
    required String title,
    required String itemsJson,
    required int timestampSec,
  }) =>
      utf8.encode('$handle|stack|$title|$itemsJson|$timestampSec');

  static List<int> clipPayload({
    required String handle,
    required String workKey,
    required String youtubeId,
    required int timestampSec,
  }) =>
      utf8.encode('$handle|clip|$workKey|$youtubeId|$timestampSec');
}
