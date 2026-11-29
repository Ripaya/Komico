import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Encrypted on-device cookie vault backed by Android Keystore / iOS Keychain.
/// SECURITY INVARIANT (Section 5.3):
/// Cookies stored here are NEVER exported in backups, Gist vaults, or logs.
class SecureCookieVault {
  static const _prefix = 'komara_cookie_v1_';
  final FlutterSecureStorage _storage;

  SecureCookieVault({FlutterSecureStorage? storage})
      : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(encryptedSharedPreferences: true),
              iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device),
            );

  Future<void> saveCookies(String sourceId, Map<String, String> cookies) async {
    await _storage.write(
      key: '$_prefix$sourceId',
      value: jsonEncode(cookies),
    );
  }

  Future<Map<String, String>> loadCookies(String sourceId) async {
    final raw = await _storage.read(key: '$_prefix$sourceId');
    if (raw == null || raw.isEmpty) return const {};
    try {
      final decoded = jsonDecode(raw) as Map;
      return decoded.map((k, v) => MapEntry(k.toString(), v.toString()));
    } catch (_) {
      return const {};
    }
  }

  Future<String> buildCookieHeader(String sourceId) async {
    final map = await loadCookies(sourceId);
    return map.entries.map((e) => '${e.key}=${e.value}').join('; ');
  }

  Future<bool> hasSession(String sourceId) async {
    final map = await loadCookies(sourceId);
    return map.isNotEmpty;
  }

  Future<void> clearSource(String sourceId) async {
    await _storage.delete(key: '$_prefix$sourceId');
  }

  Future<void> clearAllWebCookies() async {
    final all = await _storage.readAll();
    for (final key in all.keys) {
      if (key.startsWith(_prefix)) {
        await _storage.delete(key: key);
      }
    }
  }
}
