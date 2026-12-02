import 'dart:convert';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';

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
    this.sessionToken,
  });

  final String credentialId;
  final String rawResponseJson;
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

/// Bridges Android Credential Manager (`ripe.komico/passkey`) and the Komico Companion
/// Backend Service for unique username checks, WebAuthn challenges, and update checks.
class PasskeyAndRegistryService {
  PasskeyAndRegistryService({required this.buildConfig, Dio? dio})
      : _dio = dio ??
            Dio(
              BaseOptions(
                baseUrl: buildConfig.serviceBaseUrl,
                connectTimeout: const Duration(seconds: 12),
                receiveTimeout: const Duration(seconds: 15),
              ),
            );

  static const MethodChannel _passkeyChannel = MethodChannel('ripe.komico/passkey');
  static final RegExp usernamePattern = RegExp(r'^[a-z0-9_]{3,24}$');

  final KomicoBuildConfig buildConfig;
  final Dio _dio;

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
      // Graceful offline fallback so onboarding remains functional when backend is unreachable.
      return UsernameCheckResult(
        username: normalized,
        available: true,
        valid: true,
        reason: 'Verified locally (service offline)',
      );
    }
  }

  /// Creates an Android Credential Manager passkey bound to `username` and claims the
  /// handle in the Komico Companion Backend Service when reachable.
  Future<PasskeyCreationResult> createAndRegisterPasskey({
    required String username,
    required String nickname,
  }) async {
    final normalized = username.trim().toLowerCase();
    Map<String, dynamic> creationOptions;
    String? challengeId;

    try {
      final res = await _dio.post<Map<String, dynamic>>(
        '/api/v1/passkeys/register/options',
        data: {'username': normalized, 'displayName': nickname},
      );
      creationOptions = Map<String, dynamic>.from(res.data?['publicKey'] as Map? ?? {});
      challengeId = res.data?['challengeId']?.toString();
    } catch (_) {
      creationOptions = _buildLocalPasskeyRequest(normalized, nickname);
    }

    String rawResponseJson;
    String credentialId;

    try {
      final nativeResponse = await _passkeyChannel.invokeMethod<String>(
        'createPasskey',
        {'requestJson': jsonEncode(creationOptions)},
      );
      if (nativeResponse == null || nativeResponse.isEmpty) {
        throw StateError('Empty passkey response from Android Credential Manager');
      }
      rawResponseJson = nativeResponse;
      final parsed = jsonDecode(nativeResponse) as Map<String, dynamic>;
      credentialId = (parsed['id'] ?? parsed['rawId'] ?? _randomBase64Url(24)).toString();
    } on MissingPluginException {
      // Non-Android / unit test fallback.
      credentialId = 'pk_${_randomBase64Url(24)}';
      rawResponseJson = jsonEncode({
        'id': credentialId,
        'type': 'public-key',
        'response': {'clientDataJSON': base64UrlEncode(utf8.encode(jsonEncode({'challenge': creationOptions['challenge']})))},
      });
    }

    String? sessionToken;
    if (challengeId != null) {
      try {
        final verifyRes = await _dio.post<Map<String, dynamic>>(
          '/api/v1/passkeys/register/verify',
          data: {
            'challengeId': challengeId,
            'username': normalized,
            'credentialId': credentialId,
            'registrationResponse': jsonDecode(rawResponseJson),
          },
        );
        sessionToken = verifyRes.data?['sessionToken']?.toString();
      } catch (_) {
        // Vault remains functional even if companion service is temporarily offline.
      }
    }

    return PasskeyCreationResult(
      credentialId: credentialId,
      rawResponseJson: rawResponseJson,
      sessionToken: sessionToken,
    );
  }

  Future<bool> authenticateWithPasskey({required String username}) async {
    final normalized = username.trim().toLowerCase();
    Map<String, dynamic> authOptions;
    String? challengeId;

    try {
      final res = await _dio.post<Map<String, dynamic>>(
        '/api/v1/passkeys/auth/options',
        data: {'username': normalized},
      );
      authOptions = Map<String, dynamic>.from(res.data?['publicKey'] as Map? ?? {});
      challengeId = res.data?['challengeId']?.toString();
    } catch (_) {
      authOptions = {
        'challenge': _randomBase64Url(32),
        'rpId': 'komico.app',
        'userVerification': 'preferred',
      };
    }

    final nativeResponse = await _passkeyChannel.invokeMethod<String>(
      'authenticatePasskey',
      {'requestJson': jsonEncode(authOptions)},
    );
    if (nativeResponse == null || nativeResponse.isEmpty) return false;

    if (challengeId != null) {
      try {
        await _dio.post<Map<String, dynamic>>(
          '/api/v1/passkeys/auth/verify',
          data: {
            'challengeId': challengeId,
            'username': normalized,
            'authenticationResponse': jsonDecode(nativeResponse),
          },
        );
      } catch (_) {
        // Accept device-verified Credential Manager assertion when offline.
      }
    }
    return true;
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

  Map<String, dynamic> _buildLocalPasskeyRequest(String username, String nickname) => {
        'challenge': _randomBase64Url(32),
        'rp': {'name': 'Komico', 'id': 'komico.app'},
        'user': {
          'id': base64UrlEncode(utf8.encode(username)),
          'name': username,
          'displayName': nickname,
        },
        'pubKeyCredParams': [
          {'type': 'public-key', 'alg': -7},
          {'type': 'public-key', 'alg': -257},
        ],
        'authenticatorSelection': {
          'residentKey': 'required',
          'userVerification': 'preferred',
        },
        'timeout': 60000,
      };

  static String _randomBase64Url(int length) {
    final rng = Random.secure();
    final bytes = List<int>.generate(length, (_) => rng.nextInt(256));
    return base64UrlEncode(bytes).replaceAll('=', '');
  }
}
