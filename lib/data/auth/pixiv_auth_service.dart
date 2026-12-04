import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:comic_reader/core/models/fetch_config.dart';
import 'package:comic_reader/data/local/secure_store.dart';
import 'package:comic_reader/data/remote/http_client.dart';

/// PKCE login and token lifecycle for the Pixiv Android App API.
/// Tokens are persisted in the platform secure store (Android Keystore on Android).
class PixivAuthService {
  static const String _storageKey = 'illustrationhub.pixiv.oauth';
  static const String redirectUri =
      'https://app-api.pixiv.net/web/v1/users/auth/pixiv/callback';
  static const String _clientId = 'MOBrBDS8blbauoSck0ZfDbtuzpyT';
  static const String _clientSecret = 'lsACyCD94FhDUtGTXi3QzcFE2uU1hqtDaKeqrdwj';
  static const String _hashSalt =
      '28c1fdd170a5204386cb1313c7077b34f83e4aaf4aa829ce78c231e05b0bae2c';

  final HttpClient _httpClient;
  final SecureStore _secureStore;

  String _accessToken = '';
  String _refreshToken = '';
  DateTime? _expiresAt;
  bool _loaded = false;

  PixivAuthService({
    required HttpClient httpClient,
    required SecureStore secureStore,
  })  : _httpClient = httpClient,
        _secureStore = secureStore;

  bool get isAuthenticated => _refreshToken.isNotEmpty;
  String get accessToken => _accessToken;

  Future<void> restore() async {
    if (_loaded) return;
    _loaded = true;
    final raw = await _secureStore.read(_storageKey);
    if (raw == null || raw.isEmpty) return;
    try {
      final json = jsonDecode(raw) as Map<String, dynamic>;
      _accessToken = json['accessToken'] as String? ?? '';
      _refreshToken = json['refreshToken'] as String? ?? '';
      final expires = (json['expiresAt'] as num?)?.toInt();
      _expiresAt = expires == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(expires, isUtc: true);
    } catch (_) {
      await _secureStore.delete(_storageKey);
      _accessToken = '';
      _refreshToken = '';
      _expiresAt = null;
    }
  }

  PixivLoginSession createLoginSession() {
    final verifier = _randomUrlSafe(64);
    final state = _randomUrlSafe(24);
    final challenge = base64Url.encode(sha256.convert(utf8.encode(verifier)).bytes)
        .replaceAll('=', '');
    final loginUri = Uri.https('app-api.pixiv.net', '/web/v1/login', {
      'code_challenge': challenge,
      'code_challenge_method': 'S256',
      'client': 'pixiv-android',
      'state': state,
    });
    return PixivLoginSession(
      loginUri: loginUri,
      codeVerifier: verifier,
      state: state,
    );
  }

  Future<void> exchangeAuthorizationCode({
    required String code,
    required String codeVerifier,
  }) async {
    await restore();
    final data = await _postToken({
      'grant_type': 'authorization_code',
      'client_id': _clientId,
      'client_secret': _clientSecret,
      'code': code,
      'code_verifier': codeVerifier,
      'redirect_uri': redirectUri,
      'include_policy': 'true',
      'get_secure_url': 'true',
      'Device_token': 'pixiv',
    });
    await _saveTokenResponse(data);
  }

  /// Refreshes proactively before expiry. Throws when the user has not logged in.
  Future<void> ensureValidToken() async {
    await restore();
    if (_refreshToken.isEmpty) {
      throw StateError('请先在设置 > 插件管理中登录 Pixiv');
    }
    final expiresSoon = _expiresAt == null ||
        DateTime.now().toUtc().isAfter(
          _expiresAt!.subtract(const Duration(seconds: 90)),
        );
    if (_accessToken.isNotEmpty && !expiresSoon) return;

    final data = await _postToken({
      'grant_type': 'refresh_token',
      'client_id': _clientId,
      'client_secret': _clientSecret,
      'refresh_token': _refreshToken,
      'include_policy': 'true',
      'get_secure_url': 'true',
      'Device_token': 'pixiv',
    });
    await _saveTokenResponse(data);
  }

  Future<void> logout() async {
    _accessToken = '';
    _refreshToken = '';
    _expiresAt = null;
    await _secureStore.delete(_storageKey);
  }

  Future<Map<String, dynamic>> _postToken(Map<String, String> fields) async {
    final utc = DateTime.now().toUtc().toIso8601String();
    final time = '${utc.split('.').first}+00:00';
    final hash = md5.convert(utf8.encode('$time$_hashSalt')).toString();
    final body = Uri(queryParameters: fields).query;
    final response = await _httpClient.execute(FetchConfig(
      url: 'https://oauth.secure.pixiv.net/auth/token',
      method: HttpMethod.post,
      body: body,
      headers: {
        'Content-Type': 'application/x-www-form-urlencoded',
        'Accept': 'application/json',
        'X-Client-Time': time,
        'X-Client-Hash': hash,
        'App-OS': 'Android',
        'App-OS-Version': '12',
        'App-Version': '5.0.166',
        'User-Agent': 'PixivAndroidApp/5.0.166 (Android 12; IllustrationHub)',
      },
      timeout: const Duration(seconds: 30),
    ));

    final value = response.data;
    final parsed = value is Map
        ? Map<String, dynamic>.from(value)
        : jsonDecode(value.toString()) as Map<String, dynamic>;
    final nestedError = parsed['error'];
    if (nestedError != null) {
      throw StateError('Pixiv OAuth 错误：$nestedError');
    }
    return parsed;
  }

  Future<void> _saveTokenResponse(Map<String, dynamic> data) async {
    final access = data['access_token'] as String? ?? '';
    final refresh = data['refresh_token'] as String? ?? _refreshToken;
    final expiresIn = (data['expires_in'] as num?)?.toInt() ?? 3600;
    if (access.isEmpty || refresh.isEmpty) {
      throw StateError('Pixiv 未返回有效令牌');
    }
    _accessToken = access;
    _refreshToken = refresh;
    _expiresAt = DateTime.now().toUtc().add(Duration(seconds: expiresIn));
    await _secureStore.write(
      _storageKey,
      jsonEncode({
        'accessToken': _accessToken,
        'refreshToken': _refreshToken,
        'expiresAt': _expiresAt!.millisecondsSinceEpoch,
      }),
    );
  }

  String _randomUrlSafe(int length) {
    const alphabet =
        'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~';
    final random = Random.secure();
    return List.generate(length, (_) => alphabet[random.nextInt(alphabet.length)])
        .join();
  }
}

class PixivLoginSession {
  final Uri loginUri;
  final String codeVerifier;
  final String state;

  const PixivLoginSession({
    required this.loginUri,
    required this.codeVerifier,
    required this.state,
  });
}
