import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:comic_reader/data/local/auth_store.dart';
import 'package:comic_reader/data/local/local_storage.dart';
import 'package:comic_reader/data/local/secure_store.dart';

class MockLocalStorage extends Mock implements LocalStorage {}
class MockSecureStore extends Mock implements SecureStore {}

void main() {
  late MockLocalStorage local;
  late MockSecureStore secure;
  late AuthStore store;
  final localValues = <String, dynamic>{};
  final secureValues = <String, String>{};

  setUp(() {
    local = MockLocalStorage();
    secure = MockSecureStore();
    localValues.clear();
    secureValues.clear();
    when(() => local.read(any())).thenAnswer((invocation) async =>
        localValues[invocation.positionalArguments.first as String]);
    when(() => local.write(any(), any())).thenAnswer((invocation) async {
      localValues[invocation.positionalArguments.first as String] =
          invocation.positionalArguments[1];
    });
    when(() => secure.read(any())).thenAnswer((invocation) async =>
        secureValues[invocation.positionalArguments.first as String]);
    when(() => secure.write(any(), any())).thenAnswer((invocation) async {
      secureValues[invocation.positionalArguments.first as String] =
          invocation.positionalArguments[1] as String;
    });
    when(() => secure.delete(any())).thenAnswer((invocation) async {
      secureValues.remove(invocation.positionalArguments.first as String);
    });
    when(() => secure.contains(any())).thenAnswer((invocation) async =>
        secureValues.containsKey(invocation.positionalArguments.first as String));
    store = AuthStore(storage: local, secureStore: secure);
  });

  test('cookies are stored securely and omitted from ordinary storage', () async {
    await store.saveExtra('example', {'cookie': 'sid=secret', 'userAgent': 'test-agent'});
    final ordinary = localValues['auth'] as Map;
    expect(ordinary['example'], isNot(contains('cookie')));
    expect(secureValues['illustrationhub.auth.source.example'], contains('sid=secret'));
    expect(store.getCookie('example'), 'sid=secret');
  });

  test('secure cookie is restored after app restart', () async {
    localValues['auth'] = {'example': <String, dynamic>{}};
    secureValues['illustrationhub.auth.source.example'] =
        jsonEncode({'cookie': 'sid=restored'});
    final restored = AuthStore(storage: local, secureStore: secure);
    await restored.init();
    expect(restored.getCookie('example'), 'sid=restored');
  });

  test('clearing cookie preserves other secure tokens', () async {
    await store.saveExtra('example', {
      'cookie': 'sid=secret',
      'refreshToken': 'refresh-secret',
    });
    await store.clearCookie('example');
    expect(store.getCookie('example'), isNull);
    final secureRecord = jsonDecode(
      secureValues['illustrationhub.auth.source.example']!,
    ) as Map;
    expect(secureRecord['refreshToken'], 'refresh-secret');
    expect(secureRecord.containsKey('cookie'), isFalse);
  });
}
