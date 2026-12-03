import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_appauth/flutter_appauth.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:http/http.dart' as http;

import 'models.dart';

class CloudVaultSnapshot {
  const CloudVaultSnapshot({
    this.profile,
    this.preferences,
    this.library,
    this.history,
  });

  final UserProfile? profile;
  final UserPreferences? preferences;
  final LibraryPayload? library;
  final HistoryPayload? history;

  bool get exists => profile != null || preferences != null || library != null || history != null;
}

class CloudAccountExistsException implements Exception {
  const CloudAccountExistsException(this.providerName);
  final String providerName;

  @override
  String toString() =>
      'A Komico vault already exists in your $providerName account. Please log in instead of creating a new account.';
}

abstract class CloudVaultAdapter {
  AuthProviderType get providerType;
  Future<bool> vaultExists();
  Future<CloudVaultSnapshot> pullVault();
  Future<void> pushFiles(Map<String, Map<String, dynamic>> files);
}

class _GoogleAuthClient extends http.BaseClient {
  _GoogleAuthClient(this._headers);
  final Map<String, String> _headers;
  final http.Client _inner = http.Client();

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    request.headers.addAll(_headers);
    return _inner.send(request);
  }

  @override
  void close() => _inner.close();
}

/// Google Drive zero-backend sync adapter storing the exact 4 JSON files in a dedicated `Komico` folder.
class GoogleDriveVaultAdapter implements CloudVaultAdapter {
  GoogleDriveVaultAdapter({required this.authHeaders});

  final Map<String, String> authHeaders;
  static const String folderName = 'Komico';
  static const List<String> managedFiles = [
    'profile.json',
    'preferences.json',
    'library.json',
    'history.json',
  ];

  @override
  AuthProviderType get providerType => AuthProviderType.google;

  Future<T> _withDrive<T>(Future<T> Function(drive.DriveApi api) fn) async {
    final client = _GoogleAuthClient(authHeaders);
    try {
      final api = drive.DriveApi(client);
      return await fn(api);
    } finally {
      client.close();
    }
  }

  Future<String?> _findKomicoFolderId(drive.DriveApi api) async {
    final query =
        "name = '$folderName' and mimeType = 'application/vnd.google-apps.folder' and trashed = false";
    final result = await api.files.list(q: query, spaces: 'drive', $fields: 'files(id, name)');
    final files = result.files;
    if (files == null || files.isEmpty) return null;
    return files.first.id;
  }

  Future<String> _ensureKomicoFolderId(drive.DriveApi api) async {
    final existing = await _findKomicoFolderId(api);
    if (existing != null) return existing;
    final folder = drive.File()
      ..name = folderName
      ..mimeType = 'application/vnd.google-apps.folder';
    final created = await api.files.create(folder, $fields: 'id');
    return created.id!;
  }

  @override
  Future<bool> vaultExists() => _withDrive((api) async {
        final folderId = await _findKomicoFolderId(api);
        if (folderId == null) return false;
        final res = await api.files.list(
          q: "'$folderId' in parents and name = 'profile.json' and trashed = false",
          $fields: 'files(id)',
        );
        return (res.files ?? []).isNotEmpty;
      });

  @override
  Future<CloudVaultSnapshot> pullVault() => _withDrive((api) async {
        final folderId = await _findKomicoFolderId(api);
        if (folderId == null) return const CloudVaultSnapshot();

        final list = await api.files.list(
          q: "'$folderId' in parents and trashed = false",
          $fields: 'files(id, name)',
        );
        final fileMap = <String, Map<String, dynamic>>{};
        for (final file in list.files ?? <drive.File>[]) {
          final name = file.name;
          final id = file.id;
          if (name == null || id == null || !managedFiles.contains(name)) continue;
          try {
            final media = await api.files.get(
              id,
              downloadOptions: drive.DownloadOptions.fullMedia,
            ) as drive.Media;
            final bytes = await media.stream.expand((chunk) => chunk).toList();
            final decoded = jsonDecode(utf8.decode(bytes));
            if (decoded is Map<String, dynamic>) {
              fileMap[name] = decoded;
            }
          } catch (_) {
            // Skip malformed individual vault file rather than aborting entire sync.
          }
        }

        return _snapshotFromJsonMap(fileMap);
      });

  @override
  Future<void> pushFiles(Map<String, Map<String, dynamic>> files) => _withDrive((api) async {
        final folderId = await _ensureKomicoFolderId(api);
        final existingList = await api.files.list(
          q: "'$folderId' in parents and trashed = false",
          $fields: 'files(id, name)',
        );
        final existingByName = <String, String>{
          for (final f in existingList.files ?? <drive.File>[])
            if (f.name != null && f.id != null) f.name!: f.id!,
        };

        for (final entry in files.entries) {
          final payloadBytes = utf8.encode(encodePrettyJson(entry.value));
          final media = drive.Media(Stream.value(payloadBytes), payloadBytes.length);
          final existingId = existingByName[entry.key];

          if (existingId != null) {
            await api.files.update(drive.File()..name = entry.key, existingId, uploadMedia: media);
          } else {
            final meta = drive.File()
              ..name = entry.key
              ..parents = [folderId]
              ..mimeType = 'application/json';
            await api.files.create(meta, uploadMedia: media);
          }
        }
      });
}

/// GitHub Secret Gist zero-backend sync adapter storing all 4 JSON files in `komico_vault`.
class GitHubGistVaultAdapter implements CloudVaultAdapter {
  GitHubGistVaultAdapter({required this.accessToken, Dio? dio})
      : _dio = dio ??
            Dio(
              BaseOptions(
                baseUrl: 'https://api.github.com',
                headers: {
                  'Accept': 'application/vnd.github+json',
                  'X-GitHub-Api-Version': '2022-11-28',
                },
                connectTimeout: const Duration(seconds: 15),
                receiveTimeout: const Duration(seconds: 25),
              ),
            );

  final String accessToken;
  final Dio _dio;
  static const String gistDescription = 'komico_vault';

  @override
  AuthProviderType get providerType => AuthProviderType.github;

  Options get _authOptions => Options(headers: {'Authorization': 'Bearer $accessToken'});

  Future<Map<String, dynamic>?> _findVaultGist() async {
    final response = await _dio.get<List<dynamic>>(
      '/gists',
      queryParameters: {'per_page': 50},
      options: _authOptions,
    );
    final gists = response.data ?? [];
    for (final raw in gists) {
      if (raw is! Map<String, dynamic>) continue;
      final desc = (raw['description'] ?? '').toString().trim();
      final files = raw['files'] as Map<String, dynamic>? ?? {};
      if (desc == gistDescription ||
          (files.containsKey('profile.json') && files.containsKey('preferences.json'))) {
        return raw;
      }
    }
    return null;
  }

  @override
  Future<bool> vaultExists() async {
    final gist = await _findVaultGist();
    return gist != null;
  }

  @override
  Future<CloudVaultSnapshot> pullVault() async {
    final summary = await _findVaultGist();
    if (summary == null) return const CloudVaultSnapshot();
    final gistId = summary['id']?.toString();
    if (gistId == null) return const CloudVaultSnapshot();

    final full = await _dio.get<Map<String, dynamic>>('/gists/$gistId', options: _authOptions);
    final files = (full.data?['files'] as Map<String, dynamic>?) ?? {};
    final parsed = <String, Map<String, dynamic>>{};

    for (final name in GoogleDriveVaultAdapter.managedFiles) {
      final fileObj = files[name] as Map<String, dynamic>?;
      if (fileObj == null) continue;
      String? content = fileObj['content']?.toString();
      final isTruncated = fileObj['truncated'] == true;
      final rawUrl = fileObj['raw_url']?.toString();
      if (isTruncated && rawUrl != null && rawUrl.isNotEmpty) {
        try {
          final rawRes = await _dio.get<String>(rawUrl, options: _authOptions);
          if (rawRes.data != null && rawRes.data!.isNotEmpty) {
            content = rawRes.data;
          }
        } catch (_) {}
      }
      if (content == null || content.isEmpty) continue;
      try {
        final decoded = jsonDecode(content);
        if (decoded is Map<String, dynamic>) {
          parsed[name] = decoded;
        }
      } catch (_) {
        // Ignore single corrupt gist file so remaining vault state still loads.
      }
    }
    return _snapshotFromJsonMap(parsed);
  }

  @override
  Future<void> pushFiles(Map<String, Map<String, dynamic>> files) async {
    final gistFiles = <String, dynamic>{
      for (final entry in files.entries)
        entry.key: {'content': encodePrettyJson(entry.value)},
    };
    final existing = await _findVaultGist();
    if (existing != null && existing['id'] != null) {
      await _dio.patch<Map<String, dynamic>>(
        '/gists/${existing['id']}',
        data: {'description': gistDescription, 'files': gistFiles},
        options: _authOptions,
      );
    } else {
      await _dio.post<Map<String, dynamic>>(
        '/gists',
        data: {'description': gistDescription, 'public': false, 'files': gistFiles},
        options: _authOptions,
      );
    }
  }
}

CloudVaultSnapshot _snapshotFromJsonMap(Map<String, Map<String, dynamic>> map) {
  return CloudVaultSnapshot(
    profile: map['profile.json'] != null ? UserProfile.fromJson(map['profile.json']!) : null,
    preferences: map['preferences.json'] != null ? UserPreferences.fromJson(map['preferences.json']!) : null,
    library: map['library.json'] != null ? LibraryPayload.fromJson(map['library.json']!) : null,
    history: map['history.json'] != null ? HistoryPayload.fromJson(map['history.json']!) : null,
  );
}

/// Auth & OAuth orchestrator handling Google Sign-In, GitHub OAuth (with companion backend code exchange),
/// Guest mode, One-Account Rule enforcement, and `.komico` local archive export/import.
class KomicoAuthAndSyncService {
  KomicoAuthAndSyncService({
    required this.buildConfig,
    FlutterSecureStorage? secureStorage,
    Dio? dio,
  })  : _secureStorage = secureStorage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(encryptedSharedPreferences: true),
            ),
        _dio = dio ?? Dio(BaseOptions(connectTimeout: const Duration(seconds: 15)));

  final KomicoBuildConfig buildConfig;
  final FlutterSecureStorage _secureStorage;
  final Dio _dio;
  final FlutterAppAuth _appAuth = const FlutterAppAuth();

  static const _keyProvider = 'komico_auth_provider';
  static const _keyGithubToken = 'komico_github_token';
  static const _keyGoogleToken = 'komico_google_token';
  static const _keyGoogleRefreshToken = 'komico_google_refresh_token';
  static const _keyGoogleTokenExpiry = 'komico_google_token_expiry';
  static const _keySessionToken = 'komico_service_session';

  static const _googleRedirectUrl = 'ripe.komico://oauth-callback';
  static const _googleServiceConfig = AuthorizationServiceConfiguration(
    authorizationEndpoint: 'https://accounts.google.com/o/oauth2/v2/auth',
    tokenEndpoint: 'https://oauth2.googleapis.com/token',
  );

  final GoogleSignIn _googleSignIn = GoogleSignIn(
    scopes: [drive.DriveApi.driveFileScope],
  );

  Future<AuthProviderType> loadSavedProvider() async {
    final raw = await _secureStorage.read(key: _keyProvider);
    return AuthProviderType.values.firstWhere(
      (p) => p.name == raw,
      orElse: () => AuthProviderType.none,
    );
  }

  Future<String?> _getValidGooglePkceToken() async {
    var accessToken = await _secureStorage.read(key: _keyGoogleToken);
    if (accessToken == null || accessToken.isEmpty) return null;

    final expiryRaw = await _secureStorage.read(key: _keyGoogleTokenExpiry);
    final expiry = expiryRaw != null ? DateTime.tryParse(expiryRaw) : null;
    final needsRefresh =
        expiry != null && DateTime.now().toUtc().isAfter(expiry.subtract(const Duration(minutes: 2)));

    if (needsRefresh && buildConfig.googleClientId.isNotEmpty) {
      final refreshToken = await _secureStorage.read(key: _keyGoogleRefreshToken);
      if (refreshToken != null && refreshToken.isNotEmpty) {
        try {
          final refreshed = await _appAuth.token(
            TokenRequest(
              buildConfig.googleClientId,
              _googleRedirectUrl,
              serviceConfiguration: _googleServiceConfig,
              refreshToken: refreshToken,
              scopes: const ['openid', 'email', drive.DriveApi.driveFileScope],
            ),
          );
          if (refreshed.accessToken != null && refreshed.accessToken!.isNotEmpty) {
            accessToken = refreshed.accessToken!;
            await _secureStorage.write(key: _keyGoogleToken, value: accessToken);
            if (refreshed.refreshToken != null && refreshed.refreshToken!.isNotEmpty) {
              await _secureStorage.write(key: _keyGoogleRefreshToken, value: refreshed.refreshToken);
            }
            if (refreshed.accessTokenExpirationDateTime != null) {
              await _secureStorage.write(
                key: _keyGoogleTokenExpiry,
                value: refreshed.accessTokenExpirationDateTime!.toUtc().toIso8601String(),
              );
            }
          }
        } catch (_) {
          // Return last known token so caller surfaces an auth error cleanly if rejected.
        }
      }
    }
    return accessToken;
  }

  Future<CloudVaultAdapter?> getActiveAdapter() async {
    final provider = await loadSavedProvider();
    if (provider == AuthProviderType.google) {
      final oauthToken = await _getValidGooglePkceToken();
      if (oauthToken != null && oauthToken.isNotEmpty) {
        return GoogleDriveVaultAdapter(
          authHeaders: {'Authorization': 'Bearer $oauthToken'},
        );
      }
      final account = _googleSignIn.currentUser ?? await _googleSignIn.signInSilently();
      if (account == null) return null;
      final headers = await account.authHeaders;
      return GoogleDriveVaultAdapter(authHeaders: headers);
    }
    if (provider == AuthProviderType.github) {
      final token = await _secureStorage.read(key: _keyGithubToken);
      if (token == null || token.isEmpty) return null;
      return GitHubGistVaultAdapter(accessToken: token, dio: _dio);
    }
    return null;
  }

  Future<CloudVaultSnapshot> signInWithGoogle({required bool isSignUp}) async {
    if (buildConfig.googleClientId.isNotEmpty) {
      return _signInWithGooglePkce(isSignUp: isSignUp);
    }

    try {
      final account = await _googleSignIn.signIn();
      if (account == null) {
        throw StateError('Google sign-in was cancelled.');
      }
      final headers = await account.authHeaders;
      final adapter = GoogleDriveVaultAdapter(authHeaders: headers);

      final alreadyExists = await adapter.vaultExists();
      if (isSignUp && alreadyExists) {
        await _googleSignIn.signOut();
        throw const CloudAccountExistsException('Google Drive');
      }

      await _secureStorage.write(key: _keyProvider, value: AuthProviderType.google.name);
      if (alreadyExists) {
        return await adapter.pullVault();
      }
      return const CloudVaultSnapshot();
    } on PlatformException catch (e) {
      final details = '${e.code} ${e.message ?? ''}';
      if (details.contains('10') || details.contains('sign_in_failed')) {
        throw StateError(
          'Google Sign-In requires an Android OAuth client registered for this build\'s package ID and SHA-1 fingerprint (ApiException: 10). '
          'Use GitHub Token Sign-In or Guest Mode for now.',
        );
      }
      throw StateError('Google sign-in failed: ${e.message ?? e.code}');
    }
  }

  Future<CloudVaultSnapshot> _signInWithGooglePkce({required bool isSignUp}) async {
    final tokenResponse = await _appAuth.authorizeAndExchangeCode(
      AuthorizationTokenRequest(
        buildConfig.googleClientId,
        _googleRedirectUrl,
        serviceConfiguration: _googleServiceConfig,
        scopes: const ['openid', 'email', drive.DriveApi.driveFileScope],
      ),
    );

    final accessToken = tokenResponse.accessToken;
    if (accessToken == null || accessToken.isEmpty) {
      throw StateError('Google sign-in was cancelled.');
    }

    final adapter = GoogleDriveVaultAdapter(
      authHeaders: {'Authorization': 'Bearer $accessToken'},
    );
    final alreadyExists = await adapter.vaultExists();
    if (isSignUp && alreadyExists) {
      throw const CloudAccountExistsException('Google Drive');
    }

    await _secureStorage.write(key: _keyProvider, value: AuthProviderType.google.name);
    await _secureStorage.write(key: _keyGoogleToken, value: accessToken);
    if (tokenResponse.refreshToken != null && tokenResponse.refreshToken!.isNotEmpty) {
      await _secureStorage.write(key: _keyGoogleRefreshToken, value: tokenResponse.refreshToken);
    }
    if (tokenResponse.accessTokenExpirationDateTime != null) {
      await _secureStorage.write(
        key: _keyGoogleTokenExpiry,
        value: tokenResponse.accessTokenExpirationDateTime!.toUtc().toIso8601String(),
      );
    }
    if (alreadyExists) {
      return adapter.pullVault();
    }
    return const CloudVaultSnapshot();
  }

  /// Connects GitHub Cloud Sync using a Personal Access Token (`gist`, `read:user`)
  /// stored encrypted in Android Keystore via FlutterSecureStorage.
  Future<CloudVaultSnapshot> signInWithGitHubToken(
    String rawToken, {
    required bool isSignUp,
  }) async {
    final token = rawToken.trim();
    if (token.isEmpty) {
      throw StateError('Please paste a valid GitHub Personal Access Token.');
    }

    try {
      await _dio.get<Map<String, dynamic>>(
        'https://api.github.com/user',
        options: Options(
          headers: {
            'Authorization': 'Bearer $token',
            'Accept': 'application/vnd.github+json',
          },
        ),
      );
    } on DioException catch (e) {
      if (e.response?.statusCode == 401) {
        throw StateError('Invalid or expired GitHub token. Ensure it has the "gist" scope.');
      }
      throw StateError('Could not verify GitHub token: ${e.message ?? 'network error'}');
    }

    final adapter = GitHubGistVaultAdapter(accessToken: token, dio: _dio);
    final alreadyExists = await adapter.vaultExists();
    if (isSignUp && alreadyExists) {
      throw const CloudAccountExistsException('GitHub');
    }

    await _secureStorage.write(key: _keyProvider, value: AuthProviderType.github.name);
    await _secureStorage.write(key: _keyGithubToken, value: token);

    if (alreadyExists) {
      return adapter.pullVault();
    }
    return const CloudVaultSnapshot();
  }

  Future<CloudVaultSnapshot> signInWithGitHub({required bool isSignUp}) async {
    final clientId = buildConfig.githubClientId;
    if (clientId.isEmpty) {
      throw StateError(
        'GitHub OAuth Client ID is not configured (pass --dart-define=KOMICO_GITHUB_CLIENT_ID=...).',
      );
    }

    const redirectUrl = 'ripe.komico://oauth-callback';
    const serviceConfig = AuthorizationServiceConfiguration(
      authorizationEndpoint: 'https://github.com/login/oauth/authorize',
      tokenEndpoint: 'https://github.com/login/oauth/access_token',
    );

    final authResponse = await _appAuth.authorize(
      AuthorizationRequest(
        clientId,
        redirectUrl,
        serviceConfiguration: serviceConfig,
        scopes: const ['gist', 'read:user'],
      ),
    );

    final code = authResponse.authorizationCode;
    if (code == null || code.isEmpty) {
      throw StateError('GitHub sign-in was cancelled.');
    }

    // Exchange authorization code securely via the Komico Companion Backend Service
    // so GITHUB_CLIENT_SECRET never exists inside the mobile binary.
    final tokenResponse = await _dio.post<Map<String, dynamic>>(
      '${buildConfig.serviceBaseUrl}/api/v1/oauth/github/token',
      data: {
        'code': code,
        'redirectUri': redirectUrl,
        'codeVerifier': authResponse.codeVerifier,
      },
    );

    final accessToken = tokenResponse.data?['accessToken']?.toString();
    if (accessToken == null || accessToken.isEmpty) {
      throw StateError('GitHub OAuth token exchange did not return an access token.');
    }

    final adapter = GitHubGistVaultAdapter(accessToken: accessToken, dio: _dio);
    final alreadyExists = await adapter.vaultExists();
    if (isSignUp && alreadyExists) {
      throw const CloudAccountExistsException('GitHub');
    }

    await _secureStorage.write(key: _keyProvider, value: AuthProviderType.github.name);
    await _secureStorage.write(key: _keyGithubToken, value: accessToken);

    if (alreadyExists) {
      return adapter.pullVault();
    }
    return const CloudVaultSnapshot();
  }

  Future<void> continueAsGuest() async {
    await _secureStorage.write(key: _keyProvider, value: AuthProviderType.guest.name);
  }

  Future<void> signOut() async {
    final provider = await loadSavedProvider();
    if (provider == AuthProviderType.google) {
      await _googleSignIn.signOut();
    }
    await _secureStorage.delete(key: _keyProvider);
    await _secureStorage.delete(key: _keyGithubToken);
    await _secureStorage.delete(key: _keyGoogleToken);
    await _secureStorage.delete(key: _keyGoogleRefreshToken);
    await _secureStorage.delete(key: _keyGoogleTokenExpiry);
    await _secureStorage.delete(key: _keySessionToken);
  }

  /// Last-write-wins merge for LibraryPayload using per-entry `updatedAt`.
  static LibraryPayload mergeLibraries(LibraryPayload local, LibraryPayload remote) {
    final shelves = <String>{...LibraryPayload.defaultShelves, ...local.shelves, ...remote.shelves}.toList();
    final merged = <String, LibraryEntry>{};

    for (final entry in [...remote.entries, ...local.entries]) {
      final key = '${entry.canonicalId}::${entry.sourceId}';
      final existing = merged[key];
      if (existing == null) {
        merged[key] = entry;
      } else {
        final existingTime = existing.updatedAt ?? existing.addedAt;
        final nextTime = entry.updatedAt ?? entry.addedAt;
        if (nextTime.isAfter(existingTime)) {
          merged[key] = entry;
        }
      }
    }

    final latestTime = local.updatedAt.isAfter(remote.updatedAt) ? local.updatedAt : remote.updatedAt;
    return LibraryPayload(shelves: shelves, entries: merged.values.toList(), updatedAt: latestTime);
  }

  /// Last-write-wins merge for HistoryPayload using item `updatedAt`.
  static HistoryPayload mergeHistory(HistoryPayload local, HistoryPayload remote) {
    final merged = <String, HistoryItem>{};
    for (final item in [...remote.items, ...local.items]) {
      final key = '${item.canonicalId}::${item.sourceId}::${item.chapterUrl}';
      final existing = merged[key];
      if (existing == null || item.updatedAt.isAfter(existing.updatedAt)) {
        merged[key] = item;
      }
    }
    final sorted = merged.values.toList()..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    final latestTime = local.updatedAt.isAfter(remote.updatedAt) ? local.updatedAt : remote.updatedAt;
    return HistoryPayload(items: sorted, updatedAt: latestTime);
  }

  /// Export `.komico` local backup archive (ZIP containing the 4 canonical JSON files).
  Future<File> exportKomicoBackup({
    required File destination,
    UserProfile? profile,
    required UserPreferences preferences,
    required LibraryPayload library,
    required HistoryPayload history,
  }) async {
    final archive = Archive();
    void addJsonFile(String name, Map<String, dynamic> data) {
      final bytes = utf8.encode(encodePrettyJson(data));
      archive.addFile(ArchiveFile(name, bytes.length, bytes));
    }

    if (profile != null) addJsonFile('profile.json', profile.toJson());
    addJsonFile('preferences.json', preferences.toJson());
    addJsonFile('library.json', library.toJson());
    addJsonFile('history.json', history.toJson());
    addJsonFile('manifest.json', {
      'app': 'Komico',
      'packageId': 'ripe.komico',
      'schemaVersion': 1,
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
    });

    final encoded = ZipEncoder().encode(archive);
    return destination.writeAsBytes(encoded, flush: true);
  }

  /// Import `.komico` local backup archive.
  Future<CloudVaultSnapshot> importKomicoBackup(File source) async {
    final bytes = await source.readAsBytes();
    final archive = ZipDecoder().decodeBytes(bytes);
    final files = <String, Map<String, dynamic>>{};

    for (final entry in archive) {
      if (!entry.isFile || !GoogleDriveVaultAdapter.managedFiles.contains(entry.name)) continue;
      try {
        final contentBytes = entry.content as List<int>;
        final decoded = jsonDecode(utf8.decode(contentBytes));
        if (decoded is Map<String, dynamic>) {
          files[entry.name] = decoded;
        }
      } catch (_) {
        // Ignore single malformed file inside backup archive.
      }
    }

    return _snapshotFromJsonMap(files);
  }
}
