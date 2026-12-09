import 'dart:convert';
import 'dart:io';

import 'package:comic_reader/core/models/fetch_config.dart';
import 'package:comic_reader/data/remote/http_client.dart';
import 'package:comic_reader/data/repositories/chapter_image_pipeline.dart';
import 'package:comic_reader/data/repositories/fetch_pipeline.dart';
import 'package:comic_reader/data/repositories/hanabi_chapter_decryptor.dart';
import 'package:comic_reader/data/repositories/hanabi_wasm_unscrambler.dart';
import 'package:comic_reader/data/repositories/wu55_chapter_decryptor.dart';
import 'package:comic_reader/data/sources/ehentai.dart';
import 'package:comic_reader/data/sources/hanabi_manga.dart';
import 'package:comic_reader/data/sources/hitomi.dart';
import 'package:comic_reader/data/sources/jm_comic.dart';
import 'package:comic_reader/domain/entities/entities.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class MockHttpClient extends Mock implements HttpClient {}

void main() {
  setUpAll(() {
    registerFallbackValue(const FetchConfig(url: ''));
  });

  test(
    'getChapterStream fetches JMComic scramble_id before parsing the chapter',
    () async {
      final requestedUrls = <String>[];
      final mockHttpClient = MockHttpClient();
      when(() => mockHttpClient.execute(any())).thenAnswer((invocation) async {
        final config = invocation.positionalArguments.first as FetchConfig;
        requestedUrls.add(config.url);
        final dynamic data = config.url.contains('/chapter_view_template')
            ? 'var scramble_id = 123456;'
            : {
                'name': '第1话',
                'images': ['page-1.jpg'],
                'series_id': '321',
              };
        return Response(
          data: data,
          requestOptions: RequestOptions(path: config.url),
          statusCode: 200,
        );
      });

      final fetchPipeline = FetchPipeline(mockHttpClient);
      final chapterPipeline = ChapterImagePipeline(
        mockHttpClient,
        fetchPipeline,
        Wu55ChapterDecryptor(mockHttpClient, fetchPipeline),
        HanabiChapterDecryptor(mockHttpClient, fetchPipeline),
      );

      final results = await chapterPipeline
          .getChapterStream('321', '123456', 1, JmComic())
          .toList();

      expect(requestedUrls, hasLength(2));
      expect(requestedUrls.first, contains('/chapter_view_template'));
      expect(requestedUrls.last, endsWith('/chapter'));
      expect(results, hasLength(1));
      expect(results.single.chapter.images, hasLength(1));
      expect(results.single.chapter.images.single.scrambleType, ScrambleType.jmc);
    },
  );

  test(
    'getChapterStream extracts lazy-loaded image URLs from E-Hentai image pages',
    () async {
      const imagePageUrl = 'https://e-hentai.org/s/page-token/123-1';
      const imageUrl = 'https://img.example.test/manga/page-1.jpg';
      const galleryHtml = "<div id='gdt'><a href='$imagePageUrl'>page</a></div>";
      const imagePageHtml = "<html><body><img data-src='$imageUrl' id='img'></body></html>";

      final mockHttpClient = MockHttpClient();
      when(() => mockHttpClient.execute(any())).thenAnswer((invocation) async {
        final config = invocation.positionalArguments.first as FetchConfig;
        final data = config.url.startsWith('https://e-hentai.org/s/')
            ? imagePageHtml
            : galleryHtml;
        return Response(
          data: data,
          requestOptions: RequestOptions(path: config.url),
          statusCode: 200,
        );
      });

      final fetchPipeline = FetchPipeline(mockHttpClient);
      final chapterPipeline = ChapterImagePipeline(
        mockHttpClient,
        fetchPipeline,
        Wu55ChapterDecryptor(mockHttpClient, fetchPipeline),
        HanabiChapterDecryptor(mockHttpClient, fetchPipeline),
      );

      final results = await chapterPipeline
          .getChapterStream('123_token', '1', 1, EHentai())
          .toList();

      expect(results, isNotEmpty);
      expect(results.last.chapter.images, hasLength(1));
      expect(results.last.chapter.images.single.url, imageUrl);
    },
  );

  test(
    'getChapterStream refreshes Hitomi gg.js before parsing a gallery',
    () async {
      final requestedUrls = <String>[];
      const hash = '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';
      const ggJs = "var gg = { m: function(g) { var o = 0; switch(g) { case 1: o = 1; break; } return o; }, b: '1234567890/' };";
      final galleryJs = jsonEncode({
        'id': 12345,
        'title': 'Test gallery',
        'files': [
          {
            'hash': hash,
            'name': 'page.webp',
            'haswebp': 1,
            'hasavif': 0,
          },
        ],
      });

      final mockHttpClient = MockHttpClient();
      when(() => mockHttpClient.execute(any())).thenAnswer((invocation) async {
        final config = invocation.positionalArguments.first as FetchConfig;
        requestedUrls.add(config.url);
        final data = config.url.endsWith('/gg.js') ? ggJs : 'var galleryinfo = $galleryJs;';
        return Response(
          data: data,
          requestOptions: RequestOptions(path: config.url),
          statusCode: 200,
        );
      });

      final fetchPipeline = FetchPipeline(mockHttpClient);
      final chapterPipeline = ChapterImagePipeline(
        mockHttpClient,
        fetchPipeline,
        Wu55ChapterDecryptor(mockHttpClient, fetchPipeline),
        HanabiChapterDecryptor(mockHttpClient, fetchPipeline),
      );

      final results = await chapterPipeline
          .getChapterStream('12345', '12345', 1, Hitomi())
          .toList();

      expect(requestedUrls, hasLength(2));
      expect(requestedUrls.first, endsWith('/gg.js'));
      expect(requestedUrls.last, endsWith('/galleries/12345.js'));
      expect(results, hasLength(1));
      expect(results.single.chapter.images, hasLength(1));
      expect(results.single.chapter.images.single.url, contains('1234567890/'));
    },
  );

  test(
    'ChapterImagePipeline.getChapter runs a HanabiManga chapter fetch '
    'through the real decryptor+unscrambler end-to-end',
    () async {
      const readerApiUrl =
          'https://web.hanabimanga.com/api/reader/comic/3361/chapter-1';
      const cdnUrl = 'https://cdn.hanabimanga.top/a/001.webp';

      final wasmBytes = await File('test/fixtures/hanabi/reader.wasm').readAsBytes();
      final scrambledBytes =
          await File('test/fixtures/hanabi/scrambled_page001.webp').readAsBytes();

      final readerApiJson = jsonEncode({
        'chapter': {
          'comicId': 3361,
          'chapterSlug': 'chapter-1',
          'chapterId': 164145,
          'title': '第01话',
          'idx': 1,
          'totalPages': 1,
        },
        'pages': [
          {'index': 0, 'page': '001', 'url': cdnUrl},
        ],
        'metadata': {
          'expiresIn': 7200,
          'scrambleInfo': {
            'ticket': 'Qi7trobdcZGeZuodLH1829AVM+00eSykQq83KThsKIM=',
            'nonce': 'ZkfsVQTteF2Ab4Ha',
            'cols': 4,
            'rows': 4,
          },
        },
      });

      final mockHttpClient = MockHttpClient();
      // Route by URL: the reader-API manifest request gets the hand-written
      // JSON above; anything else (the CDN scrambled-image download) gets
      // the real fixture webp bytes -- mocking only the network, letting
      // the real HanabiChapterDecryptor + HanabiWasmUnscrambler run against
      // real fixture data for the rest of the pipeline.
      when(() => mockHttpClient.execute(any())).thenAnswer((invocation) async {
        final config = invocation.positionalArguments.first as FetchConfig;
        if (config.url == readerApiUrl) {
          return Response(
            data: readerApiJson,
            requestOptions: RequestOptions(path: config.url),
            statusCode: 200,
          );
        }
        return Response(
          data: scrambledBytes,
          requestOptions: RequestOptions(path: config.url),
          statusCode: 200,
        );
      });

      final pipeline = FetchPipeline(mockHttpClient);
      final unscrambler = HanabiWasmUnscrambler();
      await unscrambler.ensureLoaded(wasmBytesOverride: wasmBytes);
      final hanabiDecryptor = HanabiChapterDecryptor(mockHttpClient, pipeline, unscrambler);
      final wu55Decryptor = Wu55ChapterDecryptor(mockHttpClient, pipeline);

      final chapterPipeline = ChapterImagePipeline(
        mockHttpClient,
        pipeline,
        wu55Decryptor,
        hanabiDecryptor,
      );

      final source = HanabiManga();

      final result = await chapterPipeline.getChapter('3361', 'chapter-1', 1, source);

      expect(result.chapter.title, '第01话');
      expect(result.chapter.images.length, 1);
      for (final image in result.chapter.images) {
        expect(image.scrambleType, ScrambleType.none);
        expect(image.url.startsWith('data:image/png;base64,'), isTrue);
      }
    },
  );

  test(
    'ChapterImagePipeline bounds HanabiManga image-decryption concurrency '
    'instead of firing every page at once (regression guard for the CDN '
    'receive-timeout bug caused by an earlier unbounded Future.wait over '
    'the whole chapter), and yields progressively rather than in one lump',
    () async {
      const readerApiUrl =
          'https://web.hanabimanga.com/api/reader/comic/3361/chapter-1';
      const pageCount = 7; // > the sliding window's maxConcurrent (4)

      final wasmBytes = await File('test/fixtures/hanabi/reader.wasm').readAsBytes();
      final scrambledBytes =
          await File('test/fixtures/hanabi/scrambled_page001.webp').readAsBytes();

      final readerApiJson = jsonEncode({
        'chapter': {
          'comicId': 3361,
          'chapterSlug': 'chapter-1',
          'chapterId': 164145,
          'title': '第01话',
          'idx': 1,
          'totalPages': pageCount,
        },
        'pages': [
          for (var i = 0; i < pageCount; i++)
            {
              'index': i,
              'page': (i + 1).toString().padLeft(3, '0'),
              'url': 'https://cdn.hanabimanga.top/a/${i + 1}.webp',
            },
        ],
        'metadata': {
          'expiresIn': 7200,
          'scrambleInfo': {
            'ticket': 'Qi7trobdcZGeZuodLH1829AVM+00eSykQq83KThsKIM=',
            'nonce': 'ZkfsVQTteF2Ab4Ha',
            'cols': 4,
            'rows': 4,
          },
        },
      });

      var inFlightCdnRequests = 0;
      var maxConcurrentCdnRequests = 0;
      final mockHttpClient = MockHttpClient();
      when(() => mockHttpClient.execute(any())).thenAnswer((invocation) async {
        final config = invocation.positionalArguments.first as FetchConfig;
        if (config.url == readerApiUrl) {
          return Response(
            data: readerApiJson,
            requestOptions: RequestOptions(path: config.url),
            statusCode: 200,
          );
        }
        // A CDN image download: track how many are in flight at once so we
        // can assert the pipeline never exceeds its intended batch size,
        // regardless of how many pages the chapter has.
        inFlightCdnRequests++;
        maxConcurrentCdnRequests =
            maxConcurrentCdnRequests < inFlightCdnRequests
                ? inFlightCdnRequests
                : maxConcurrentCdnRequests;
        await Future.delayed(const Duration(milliseconds: 20));
        inFlightCdnRequests--;
        return Response(
          data: scrambledBytes,
          requestOptions: RequestOptions(path: config.url),
          statusCode: 200,
        );
      });

      final pipeline = FetchPipeline(mockHttpClient);
      final unscrambler = HanabiWasmUnscrambler();
      await unscrambler.ensureLoaded(wasmBytesOverride: wasmBytes);
      final hanabiDecryptor = HanabiChapterDecryptor(mockHttpClient, pipeline, unscrambler);
      final wu55Decryptor = Wu55ChapterDecryptor(mockHttpClient, pipeline);

      final chapterPipeline = ChapterImagePipeline(
        mockHttpClient,
        pipeline,
        wu55Decryptor,
        hanabiDecryptor,
      );

      final source = HanabiManga();

      // getChapterStream should yield progressively (more than once for a
      // 7-page chapter with batchSize=3) rather than blocking on every page
      // before a single yield.
      final emittedResultLengths = <int>[];
      await for (final partial in chapterPipeline.getChapterStream(
        '3361',
        'chapter-1',
        1,
        source,
      )) {
        emittedResultLengths.add(partial.chapter.images.length);
      }

      expect(maxConcurrentCdnRequests, lessThanOrEqualTo(4));
      expect(
        emittedResultLengths.length,
        greaterThan(1),
        reason: 'expected progressive yields (one per batch), got a single '
            'yield for the whole chapter: $emittedResultLengths',
      );
      expect(emittedResultLengths.last, pageCount);
    },
  );
}
