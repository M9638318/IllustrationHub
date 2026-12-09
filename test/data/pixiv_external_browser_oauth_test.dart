import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:comic_reader/core/models/fetch_config.dart';
import 'package:comic_reader/data/auth/pixiv_auth_service.dart';
import 'package:comic_reader/data/local/secure_store.dart';
import 'package:comic_reader/data/remote/http_client.dart';

class MockSecureStore extends Mock implements SecureStore {}

class FakeHttpClient extends HttpClient {
  FakeHttpClient(this.handler) : super();

  final Future<Response> Function(FetchConfig config) handler;
  FetchConfig? lastConfig;

  @override
  Future<Response> execute(FetchConfig config) {
    lastConfig = config;
    return handler(config);
  }
}

void main() {
  late MockSecureStore secureStore;
  late Map<String, String> secureValues;
  late FakeHttpClient httpClient;
  late PixivAuthService auth;

  setUp(() {
    secureStore = MockSecureStore();
    secureValues = <String, String>{};
    when(() => secureStore.read(any())).thenAnswer((invocation) async =>
        secureValues[invocation.positionalArguments.first as String]);
    when(() => secureStore.write(any(), any())).thenAnswer((invocation) async {
      secureValues[invocation.positionalArguments[0] as String] =
          invocation.positionalArguments[1] as String;
    });
    when(() => secureStore.delete(any())).thenAnswer((invocation) async {
      secureValues.remove(invocation.positionalArguments.first as String);
    });
    httpClient = FakeHttpClient((config) async => Response(
          requestOptions: RequestOptions(path: config.url),
          statusCode: 200,
          data: <String, dynamic>{
            'access_token': 'test-access-token',
            'refresh_token': 'test-refresh-token',
            'expires_in': 3600,
          },
        ));
    auth = PixivAuthService(
      httpClient: httpClient,
      secureStore: secureStore,
    );
  });

  test('persists PKCE verifier securely before browser handoff', () async {
    final session = auth.createLoginSession();

    await auth.savePendingLoginSession(session);

    final saved = jsonDecode(
      secureValues['illustrationhub.pixiv.oauth.pending']!,
    ) as Map<String, dynamic>;
    expect(saved['codeVerifier'], session.codeVerifier);
    expect(saved['state'], session.state);
    expect(session.loginUri.queryParameters['state'], session.state);
  });

  test('external pixiv:// callback exchanges code and restores OAuth state',
      () async {
    final session = auth.createLoginSession();
    await auth.savePendingLoginSession(session);

    final result = await auth.handleExternalOAuthCallback(Uri.parse(
      'pixiv://account/login?code=short-lived-code&state=${session.state}',
    ));

    expect(result?.isSuccess, isTrue);
    expect(auth.isAuthenticated, isTrue);
    expect(
      secureValues.containsKey('illustrationhub.pixiv.oauth.pending'),
      isFalse,
    );
    expect(
      secureValues.containsKey('illustrationhub.pixiv.oauth'),
      isTrue,
    );
    final form = Uri.splitQueryString(httpClient.lastConfig!.body as String);
    expect(form['code'], 'short-lived-code');
    expect(form['code_verifier'], session.codeVerifier);
    // Pixiv's token endpoint still expects its HTTPS callback URI; the
    // pixiv:// URI is only the browser-to-app handoff.
    expect(form['redirect_uri'], PixivAuthService.redirectUri);
  });

  test('rejects a mismatched state without exchanging the authorization code',
      () async {
    final session = auth.createLoginSession();
    await auth.savePendingLoginSession(session);

    final result = await auth.handleExternalOAuthCallback(
      Uri.parse('pixiv://account/login?code=not-valid&state=wrong-state'),
    );

    expect(result?.isSuccess, isFalse);
    expect(httpClient.lastConfig, isNull);
    expect(
      secureValues.containsKey('illustrationhub.pixiv.oauth.pending'),
      isTrue,
    );
  });

  test('accepts Pixiv HTTPS callback for manual fallback', () async {
    final session = auth.createLoginSession();
    await auth.savePendingLoginSession(session);

    final result = await auth.handleExternalOAuthCallback(Uri.https(
      'app-api.pixiv.net',
      '/web/v1/users/auth/pixiv/callback',
      {'code': 'manual-code', 'state': session.state},
    ));

    expect(result?.isSuccess, isTrue);
  });

  test('ignores unrelated deep links', () async {
    final session = auth.createLoginSession();
    await auth.savePendingLoginSession(session);

    final result = await auth.handleExternalOAuthCallback(
      Uri.parse('https://example.com/callback?code=not-pixiv'),
    );

    expect(result, isNull);
    expect(httpClient.lastConfig, isNull);
  });
}
