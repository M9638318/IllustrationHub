import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:comic_reader/core/models/fetch_config.dart';
import 'package:comic_reader/data/local/secure_store.dart';
import 'package:comic_reader/data/remote/http_client.dart';

/// PKCE login and token lifecycle for the Pixiv Android App API.
/// Tokens are persisted in the platform secure store (Android Keystore on Android).
class PixivAuthService {
  static const String _storageKey = 'illustrationhub.pixiv.oauth';
  static const String _cookieStorageKey = 'illustrationhub.pixiv.web_cookie';
  static const String _pendingLoginStorageKey =
      'illustrationhub.pixiv.oauth.pending';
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
  String _webCookie = '';
  bool _loaded = false;
  bool _handlingOAuthCallback = false;
  String? _lastHandledOAuthCallback;
  final StreamController<PixivOAuthCallbackResult> _oauthCallbackEvents =
      StreamController<PixivOAuthCallbackResult>.broadcast(sync: true);

  PixivAuthService({
    required HttpClient httpClient,
    required SecureStore secureStore,
  })  : _httpClient = httpClient,
        _secureStore = secureStore;

  /// OAuth state is independent from the Pixiv website Cookie session.
  bool get isAuthenticated => _refreshToken.isNotEmpty;
  String get accessToken => _accessToken;
  bool get hasWebCookie => _webCookie.isNotEmpty;

  /// Emits the result when an external browser returns a Pixiv OAuth callback.
  Stream<PixivOAuthCallbackResult> get oauthCallbackEvents =>
      _oauthCallbackEvents.stream;

  /// The raw Pixiv website Cookie header. Do not log or display this value.
  String get webCookie => _webCookie;

  /// Headers for Pixiv website AJAX endpoints (not the App API).
  Map<String, String> get webCookieHeaders => hasWebCookie
      ? {'Cookie': _webCookie}
      : const <String, String>{};

  Future<void> restore() async {
    if (_loaded) return;
    _loaded = true;
    final raw = await _secureStore.read(_storageKey);
    if (raw != null && raw.isNotEmpty) {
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

    // The website Cookie has its own secure-storage key and lifecycle. Logging
    // out of OAuth must never silently remove the independent web session.
    final cookie = await _secureStore.read(_cookieStorageKey);
    if (cookie != null && cookie.isNotEmpty) {
      try {
        _webCookie = normalizeCookieHeader(cookie);
      } catch (_) {
        await _secureStore.delete(_cookieStorageKey);
        _webCookie = '';
      }
    }
  }

  /// Validates and normalizes a Cookie header copied from the user's own
  /// Pixiv browser session. Requires PHPSESSID; no credentials are parsed or
  /// transmitted to any service other than Pixiv's verification endpoint.
  static String normalizeCookieHeader(String input) {
    var value = input.trim();
    if (value.toLowerCase().startsWith('cookie:')) {
      value = value.substring(7).trim();
    }
    if (value.isEmpty) {
      throw const FormatException('请粘贴包含 PHPSESSID 的 Pixiv Cookie');
    }
    if (value.length > 8192) {
      throw const FormatException('Cookie 内容过长，请只粘贴请求头中的 Cookie 值');
    }
    if (RegExp(r'[\r\n\x00-\x08\x0B\x0C\x0E-\x1F]').hasMatch(value)) {
      throw const FormatException('Cookie 不能包含换行或控制字符');
    }

    final parts = value
        .split(';')
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty)
        .toList(growable: false);
    var hasSessionId = false;
    for (final part in parts) {
      final separator = part.indexOf('=');
      if (separator <= 0) continue;
      final name = part.substring(0, separator).trim();
      final cookieValue = part.substring(separator + 1).trim();
      if (name.toUpperCase() == 'PHPSESSID' && cookieValue.isNotEmpty) {
        hasSessionId = true;
        break;
      }
    }
    if (!hasSessionId) {
      throw const FormatException(
        '没有找到有效的 PHPSESSID。请粘贴 Pixiv 网站的完整 Cookie 请求头。',
      );
    }
    return parts.join('; ');
  }

  /// Stores the Pixiv website Cookie separately from the OAuth tokens.
  Future<void> saveWebCookie(String rawCookie) async {
    await restore();
    final normalized = normalizeCookieHeader(rawCookie);
    await _secureStore.write(_cookieStorageKey, normalized);
    _webCookie = normalized;
  }

  /// Deletes only the website Cookie. OAuth access/refresh tokens are kept.
  Future<void> clearWebCookie() async {
    await restore();
    _webCookie = '';
    await _secureStore.delete(_cookieStorageKey);
  }

  /// Checks the current or supplied Cookie against Pixiv's authenticated
  /// `/ajax/user/extra` endpoint. A successful response is not treated as an
  /// OAuth login and does not replace App API authorization.
  Future<PixivCookieVerificationResult> verifyWebCookie({String? cookie}) async {
    await restore();
    late final String candidate;
    try {
      final raw = cookie ?? _webCookie;
      candidate = normalizeCookieHeader(raw);
    } on FormatException catch (error) {
      return PixivCookieVerificationResult.failure(error.message.toString());
    }

    try {
      final response = await _httpClient.execute(FetchConfig(
        url: 'https://www.pixiv.net/ajax/user/extra',
        headers: {
          ...webCookieHeaders,
          'Cookie': candidate,
          'Accept': 'application/json, text/plain, */*',
          'Accept-Language': 'zh-CN,zh;q=0.9,en;q=0.8',
          'Origin': 'https://www.pixiv.net',
          'Referer': 'https://www.pixiv.net/',
          'User-Agent':
              'Mozilla/5.0 (Linux; Android 12) AppleWebKit/537.36 '
              '(KHTML, like Gecko) Chrome/148.0.0.0 Mobile Safari/537.36',
        },
        timeout: const Duration(seconds: 20),
      ));

      final dynamic decoded = response.data is String
          ? jsonDecode(response.data as String)
          : response.data;
      if (decoded is! Map) {
        return PixivCookieVerificationResult.failure(
          'Pixiv 返回了无法识别的数据，Cookie 状态无法确认。',
        );
      }
      final result = Map<String, dynamic>.from(decoded);
      if (result['error'] == true) {
        return PixivCookieVerificationResult.failure(
          'Pixiv 未接受此 Cookie：${_safeMessage(result['message'])}',
        );
      }
      if (result['error'] == false && result['body'] is Map &&
          (result['body'] as Map).isNotEmpty) {
        final body = result['body'];
        final userName = body is Map
            ? (body['name'] ?? body['userName'] ?? body['user_name'])?.toString()
            : null;
        return PixivCookieVerificationResult.success(
          userName: userName,
        );
      }
      return PixivCookieVerificationResult.failure(
        'Pixiv 没有返回有效的登录状态。请检查 PHPSESSID 是否过期。',
      );
    } on DioException catch (error) {
      final status = error.response?.statusCode;
      if (status == 401 || status == 403) {
        return PixivCookieVerificationResult.failure(
          'Pixiv 拒绝了此 Cookie，可能已过期或需要重新登录。',
        );
      }
      if (status == 429) {
        return PixivCookieVerificationResult.failure(
          'Pixiv 暂时限制了请求，请稍后再验证。',
        );
      }
      if (error.type == DioExceptionType.connectionTimeout ||
          error.type == DioExceptionType.receiveTimeout ||
          error.type == DioExceptionType.sendTimeout ||
          error.type == DioExceptionType.connectionError) {
        return PixivCookieVerificationResult.failure(
          '网络连接失败或超时。Cookie 无法修复 DNS、代理或网络线路问题。',
        );
      }
      return PixivCookieVerificationResult.failure(
        'Cookie 验证请求失败${status == null ? '' : '（HTTP $status）'}。',
      );
    } on FormatException {
      return PixivCookieVerificationResult.failure(
        'Pixiv 返回内容不是有效 JSON，可能需要重新登录或检查网络。',
      );
    } catch (_) {
      return PixivCookieVerificationResult.failure(
        'Cookie 验证失败，请检查网络连接后重试。',
      );
    }
  }

  String _safeMessage(dynamic value) {
    final message = value?.toString().trim() ?? '';
    if (message.isEmpty) return '登录状态无效';
    return message.length > 100 ? '${message.substring(0, 100)}…' : message;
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

  /// Persists the PKCE verifier before opening the external browser. Android
  /// may keep the app process alive, recreate it, or cold-start it when Pixiv
  /// returns through `pixiv://account/login`.
  Future<void> savePendingLoginSession(PixivLoginSession session) async {
    await _secureStore.write(
      _pendingLoginStorageKey,
      jsonEncode({
        'codeVerifier': session.codeVerifier,
        'state': session.state,
      }),
    );
  }

  /// Cancels a pending browser login without touching existing OAuth tokens.
  Future<void> cancelPendingLoginSession() async {
    await _secureStore.delete(_pendingLoginStorageKey);
  }

  /// Handles Pixiv's browser-to-app callback. The authorization page may
  /// invoke `pixiv://account/login`; the HTTPS callback is also accepted so a
  /// user can paste the callback URL manually if Android routes the custom
  /// scheme to another installed Pixiv client.
  Future<PixivOAuthCallbackResult?> handleExternalOAuthCallback(
    Uri uri,
  ) async {
    if (!_isPixivOAuthCallback(uri)) return null;

    final callbackKey = uri.toString();
    if (_lastHandledOAuthCallback == callbackKey) return null;
    if (_handlingOAuthCallback) return null;
    _handlingOAuthCallback = true;

    PixivOAuthCallbackResult result;
    try {
      await restore();
      final pendingRaw = await _secureStore.read(_pendingLoginStorageKey);
      if (pendingRaw == null || pendingRaw.isEmpty) {
        result = PixivOAuthCallbackResult.failure(
          '没有找到待完成的 Pixiv 登录会话，请重新发起 OAuth 登录。',
        );
      } else {
        final pending = jsonDecode(pendingRaw) as Map<String, dynamic>;
        final verifier = pending['codeVerifier'] as String? ?? '';
        final expectedState = pending['state'] as String? ?? '';
        final returnedState = uri.queryParameters['state'];
        final code = uri.queryParameters['code'];
        final oauthError = uri.queryParameters['error'];

        if (oauthError != null && oauthError.isNotEmpty) {
          await cancelPendingLoginSession();
          result = PixivOAuthCallbackResult.failure(
            'Pixiv 登录未完成：$oauthError',
          );
        } else if (verifier.isEmpty || code == null || code.isEmpty) {
          result = PixivOAuthCallbackResult.failure(
            'Pixiv 回调中没有有效授权码，请重新登录。',
          );
        } else if (returnedState != null &&
            expectedState.isNotEmpty &&
            returnedState != expectedState) {
          // Do not discard the pending verifier on an invalid callback. A
          // legitimate callback may still arrive from the active browser.
          result = PixivOAuthCallbackResult.failure(
            'Pixiv 登录状态校验失败。请从当前登录页面重新尝试。',
          );
        } else {
          try {
            await exchangeAuthorizationCode(
              code: code,
              codeVerifier: verifier,
            );
            await cancelPendingLoginSession();
            result = PixivOAuthCallbackResult.success(
              'Pixiv OAuth 授权成功，登录凭据已安全保存。',
            );
          } catch (error) {
            // Pixiv authorization codes are short-lived and single-use. A
            // failed exchange requires a fresh PKCE login attempt.
            await cancelPendingLoginSession();
            final detail = error is StateError
                ? error.message.toString()
                : '网络请求失败或 Pixiv 暂时拒绝了令牌交换';
            result = PixivOAuthCallbackResult.failure(
              'Pixiv 授权码换取令牌失败：$detail',
            );
          }
        }
      }
      _lastHandledOAuthCallback = callbackKey;
    } catch (_) {
      result = PixivOAuthCallbackResult.failure(
        '处理 Pixiv 浏览器回调失败，请重新发起登录。',
      );
      _lastHandledOAuthCallback = callbackKey;
    } finally {
      _handlingOAuthCallback = false;
    }

    _oauthCallbackEvents.add(result);
    return result;
  }

  bool _isPixivOAuthCallback(Uri uri) {
    final isCustomScheme = uri.scheme == 'pixiv' &&
        uri.host == 'account' &&
        uri.path == '/login';
    final isHttpsCallback = uri.scheme == 'https' &&
        uri.host == 'app-api.pixiv.net' &&
        uri.path == '/web/v1/users/auth/pixiv/callback';
    return isCustomScheme || isHttpsCallback;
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

class PixivCookieVerificationResult {
  final bool isValid;
  final String message;
  final String? userName;

  const PixivCookieVerificationResult._({
    required this.isValid,
    required this.message,
    this.userName,
  });

  factory PixivCookieVerificationResult.success({String? userName}) =>
      PixivCookieVerificationResult._(
        isValid: true,
        message: userName == null || userName.isEmpty
            ? 'Pixiv Cookie 验证通过。'
            : 'Pixiv Cookie 验证通过，账号：$userName',
        userName: userName,
      );

  factory PixivCookieVerificationResult.failure(String message) =>
      PixivCookieVerificationResult._(
        isValid: false,
        message: message,
      );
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


/// A UI-safe result for an external Pixiv OAuth callback. It never contains
/// authorization codes or access/refresh tokens.
class PixivOAuthCallbackResult {
  final bool isSuccess;
  final String message;

  const PixivOAuthCallbackResult._({
    required this.isSuccess,
    required this.message,
  });

  factory PixivOAuthCallbackResult.success(String message) =>
      PixivOAuthCallbackResult._(isSuccess: true, message: message);

  factory PixivOAuthCallbackResult.failure(String message) =>
      PixivOAuthCallbackResult._(isSuccess: false, message: message);
}
