import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:comic_reader/data/auth/pixiv_auth_service.dart';
import 'package:comic_reader/data/local/secure_store.dart';
import 'package:comic_reader/data/remote/http_client.dart';
import 'package:comic_reader/data/sources/pixiv.dart';
import 'package:comic_reader/domain/entities/entities.dart';

void main() {
  late PixivSource source;

  setUp(() {
    source = PixivSource(
      authService: PixivAuthService(
        httpClient: HttpClient(),
        secureStore: SecureStore(),
      ),
    );
  });

  test('search maps Pixiv illusts into illustration summaries', () {
    final results = source.parseSearch({
      'illusts': [
        {
          'id': 123,
          'title': 'Test artwork',
          'create_date': '2026-12-01T10:00:00+09:00',
          'page_count': 2,
          'total_view': 1000,
          'total_bookmarks': 120,
          'image_urls': {
            'square_medium': 'https://i.pximg.net/c/360x360_70/img-master/test.jpg',
          },
          'user': {'name': 'artist'},
          'tags': [
            {'name': 'original'},
            {'name': 'landscape'},
          ],
        },
      ],
    });

    expect(results, hasLength(1));
    expect(results.single.workType, WorkType.illustration);
    expect(results.single.id, '123');
    expect(results.single.chapterCount, 2);
    expect(results.single.likeCount, 120);
    expect(results.single.tags, ['original', 'landscape']);
  });

  test('detail parses all Pixiv meta_pages in source order', () {
    final detail = source.parseMangaInfo({
      'illust': {
        'id': 456,
        'title': 'Two pages',
        'create_date': '2026-12-02T10:00:00+09:00',
        'page_count': 2,
        'user': {'name': 'artist'},
        'image_urls': {'medium': 'https://i.pximg.net/medium.jpg'},
        'tags': [
          {'name': 'tag_one'},
        ],
        'meta_pages': [
          {
            'image_urls': {
              'original': 'https://i.pximg.net/original_p0.jpg',
              'medium': 'https://i.pximg.net/medium_p0.jpg',
            },
          },
          {
            'image_urls': {
              'original': 'https://i.pximg.net/original_p1.jpg',
              'medium': 'https://i.pximg.net/medium_p1.jpg',
            },
          },
        ],
      },
    }, '456');

    expect(detail.workType, WorkType.illustration);
    expect(detail.artworkImages, hasLength(2));
    expect(detail.artworkImages.map((image) => image.imageUrl).toList(), [
      'https://i.pximg.net/original_p0.jpg',
      'https://i.pximg.net/original_p1.jpg',
    ]);
    expect(detail.chapters.single.id, 'artwork');
  });
  test('PKCE login session contains S256 challenge and a state token', () {
    final auth = PixivAuthService(
      httpClient: HttpClient(),
      secureStore: SecureStore(),
    );
    final session = auth.createLoginSession();
    final verifier = session.codeVerifier;
    final expectedChallenge = base64Url
        .encode(sha256.convert(utf8.encode(verifier)).bytes)
        .replaceAll('=', '');

    expect(session.loginUri.host, 'app-api.pixiv.net');
    expect(session.loginUri.path, '/web/v1/login');
    expect(session.loginUri.queryParameters['code_challenge_method'], 'S256');
    expect(session.loginUri.queryParameters['code_challenge'], expectedChallenge);
    expect(session.loginUri.queryParameters['state'], session.state);
    expect(verifier, isNotEmpty);
    expect(session.state, isNotEmpty);
  });
}
