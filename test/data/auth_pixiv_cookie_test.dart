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
            'error': false,
            'message': '',
            'body': <String, dynamic>{'name': 'test-user'},
          },
        ));
    auth = PixivAuthService(
      httpClient: httpClient,
      secureStore: secureStore,
    );
  });

  test('normalizes Cookie header and requires a non-empty PHPSESSID', () {
    expect(
      PixivAuthService.normalizeCookieHeader(
        'Cookie: PHPSESSID=abc123; device_token=xyz',
      ),
      'PHPSESSID=abc123; device_token=xyz',
    );
    expect(
      () => PixivAuthService.normalizeCookieHeader('device_token=xyz'),
      throwsFormatException,
    );
  });

  test('stores website Cookie in an independent secure key', () async {
    await auth.saveWebCookie('PHPSESSID=abc123; device_token=xyz');

    expect(auth.hasWebCookie, isTrue);
    expect(auth.webCookie, 'PHPSESSID=abc123; device_token=xyz');
    expect(
      secureValues['illustrationhub.pixiv.web_cookie'],
      'PHPSESSID=abc123; device_token=xyz',
    );
    expect(secureValues.containsKey('illustrationhub.pixiv.oauth'), isFalse);
  });

  test('restores Cookie after service recreation', () async {
    secureValues['illustrationhub.pixiv.web_cookie'] = 'PHPSESSID=restored';
    final restored = PixivAuthService(
      httpClient: httpClient,
      secureStore: secureStore,
    );

    await restored.restore();

    expect(restored.hasWebCookie, isTrue);
    expect(restored.webCookie, 'PHPSESSID=restored');
  });

  test('OAuth logout does not remove the independent website Cookie', () async {
    await auth.saveWebCookie('PHPSESSID=abc123');

    await auth.logout();

    expect(auth.hasWebCookie, isTrue);
    expect(secureValues['illustrationhub.pixiv.web_cookie'], 'PHPSESSID=abc123');
  });

  test('clear Cookie preserves an existing OAuth session', () async {
    secureValues['illustrationhub.pixiv.oauth'] =
        '{"accessToken":"access","refreshToken":"refresh"}';
    await auth.saveWebCookie('PHPSESSID=abc123');

    await auth.clearWebCookie();

    expect(auth.hasWebCookie, isFalse);
    expect(secureValues.containsKey('illustrationhub.pixiv.web_cookie'), isFalse);
    expect(auth.isAuthenticated, isTrue);
    expect(secureValues.containsKey('illustrationhub.pixiv.oauth'), isTrue);
  });

  test('verification calls Pixiv web AJAX with supplied Cookie', () async {
    final result = await auth.verifyWebCookie(
      cookie: 'PHPSESSID=abc123; device_token=xyz',
    );

    expect(result.isValid, isTrue);
    expect(result.userName, 'test-user');
    expect(httpClient.lastConfig?.url, 'https://www.pixiv.net/ajax/user/extra');
    expect(
      httpClient.lastConfig?.headers?['Cookie'],
      'PHPSESSID=abc123; device_token=xyz',
    );
  });

  test('verification rejects input without PHPSESSID before making a request',
      () async {
    final result = await auth.verifyWebCookie(cookie: 'device_token=xyz');

    expect(result.isValid, isFalse);
    expect(httpClient.lastConfig, isNull);
  });
}
