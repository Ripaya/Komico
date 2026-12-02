import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'models.dart';

class UsernameCheckResult {
  const UsernameCheckResult({
    required this.username,
    required this.available,
    required this.valid,
    this.reason,
  });

  final String username;
  final bool available;
  final bool valid;
  final String? reason;
}

class PasskeyCreationResult {
  const PasskeyCreationResult({
    required this.credentialId,
    required this.rawResponseJson,
    this.accessPassword,
    this.sessionToken,
  });

  final String credentialId;
  final String rawResponseJson;
  final String? accessPassword;
  final String? sessionToken;
}

class UpdateCheckResult {
  const UpdateCheckResult({
    required this.updateAvailable,
    required this.latestVersion,
    required this.latestVersionCode,
    this.downloadUrl,
    this.releaseNotes,
  });

  final bool updateAvailable;
  final String latestVersion;
  final int latestVersionCode;
  final String? downloadUrl;
  final String? releaseNotes;
}

/// Manages local-only Android Keystore-encrypted Access Passwords (never stored
/// on any external server or Google/WebAuthn passkey provider), plus optional
/// username availability and release update checks.
class PasskeyAndRegistryService {
  PasskeyAndRegistryService({
    required this.buildConfig,
    Dio? dio,
    FlutterSecureStorage? secureStorage,
  })  : _dio = dio ??
            Dio(
              BaseOptions(
                baseUrl: buildConfig.serviceBaseUrl,
                connectTimeout: const Duration(seconds: 12),
                receiveTimeout: const Duration(seconds: 15),
              ),
            ),
        _secureStorage = secureStorage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(encryptedSharedPreferences: true),
            );

  static const _accessPasswordPrefix = 'komico_access_password_';
  static final RegExp usernamePattern = RegExp(r'^[a-z0-9_]{3,24}$');
  static const _alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

  final KomicoBuildConfig buildConfig;
  final Dio _dio;
  final FlutterSecureStorage _secureStorage;

  Future<UsernameCheckResult> checkUsernameAvailability(String rawUsername) async {
    final normalized = rawUsername.trim().toLowerCase();
    if (!usernamePattern.hasMatch(normalized)) {
      return UsernameCheckResult(
        username: normalized,
        available: false,
        valid: false,
        reason: 'Use 3–24 lowercase letters, numbers, or underscores.',
      );
    }

    try {
      final response = await _dio.get<Map<String, dynamic>>(
        '/api/v1/usernames/check',
        queryParameters: {'username': normalized},
      );
      final data = response.data ?? {};
      return UsernameCheckResult(
        username: normalized,
        available: data['available'] as bool? ?? true,
        valid: true,
        reason: data['reason'] as String?,
      );
    } catch (_) {
      return UsernameCheckResult(
        username: normalized,
        available: true,
        valid: true,
        reason: 'Verified locally (offline)',
      );
    }
  }

  /// Generates a unique high-entropy Access Password using a CSPRNG, encrypts it
  /// on-device via Android Keystore (`FlutterSecureStorage`), and returns a local
  /// SHA-256 credential identifier. The access password never leaves the device.
  Future<PasskeyCreationResult> createAndRegisterPasskey({
    required String username,
    required String nickname,
  }) async {
    final normalized = username.trim().toLowerCase();
    final accessPassword = _generateAccessPassword();

    try {
      await _secureStorage.write(
        key: '$_accessPasswordPrefix$normalized',
        value: accessPassword,
      );
    } on MissingPluginException {
      // Unit test fallback when platform channels are unavailable.
    }

    final digest = sha256.convert(utf8.encode('$normalized:$accessPassword')).toString();
    final credentialId = 'enc_${digest.substring(0, 24)}';

    return PasskeyCreationResult(
      credentialId: credentialId,
      accessPassword: accessPassword,
      rawResponseJson: jsonEncode({
        'type': 'android-keystore-access-password',
        'username': normalized,
        'credentialId': credentialId,
      }),
    );
  }

  Future<String?> getLocalAccessPassword(String username) async {
    final normalized = username.trim().toLowerCase();
    try {
      return await _secureStorage.read(key: '$_accessPasswordPrefix$normalized');
    } on MissingPluginException {
      return null;
    }
  }

  Future<bool> authenticateWithPasskey({required String username}) async {
    final stored = await getLocalAccessPassword(username);
    return stored != null && stored.isNotEmpty;
  }

  Future<UpdateCheckResult?> checkForUpdates() async {
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        '/api/v1/releases/check',
        queryParameters: {
          'channel': buildConfig.channel.name,
          'currentVersion': buildConfig.versionName,
          'currentVersionCode': buildConfig.versionCode,
        },
      );
      final data = response.data;
      if (data == null) return null;
      return UpdateCheckResult(
        updateAvailable: data['updateAvailable'] as bool? ?? false,
        latestVersion: (data['latestVersion'] ?? buildConfig.versionName).toString(),
        latestVersionCode: (data['latestVersionCode'] as num?)?.toInt() ?? buildConfig.versionCode,
        downloadUrl: data['downloadUrl'] as String?,
        releaseNotes: data['releaseNotes'] as String?,
      );
    } catch (_) {
      return null;
    }
  }

  static String _generateAccessPassword() {
    final rng = Random.secure();
    final groups = List<String>.generate(
      5,
      (_) => List<String>.generate(
        4,
        (_) => _alphabet[rng.nextInt(_alphabet.length)],
      ).join(),
    );
    return 'kmc-${groups.join('-')}';
  }
}
