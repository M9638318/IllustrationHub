import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:comic_reader/core/models/fetch_config.dart';
import 'package:comic_reader/data/remote/webview_fetcher.dart';
import 'package:comic_reader/data/remote/cloudflare_interceptor.dart';

/// HTTP client wrapper around Dio for making network requests.
class HttpClient {
  final Dio _dio;

  /// Optional WebView-based fetcher for Cloudflare-protected sources that
  /// require the browser's TLS/JA3 fingerprint. When a request's
  /// `extra['useWebViewFetch']` is true and the fetcher is supported on this
  /// platform, the request is issued through the WebView instead of Dio.
  final WebViewFetcher? _webViewFetcher;

  HttpClient({Dio? dio, WebViewFetcher? webViewFetcher})
      : _dio = dio ?? Dio(),
        _webViewFetcher = webViewFetcher {
    _dio.options.connectTimeout = const Duration(seconds: 15);
    _dio.options.receiveTimeout = const Duration(seconds: 30);
    _dio.options.sendTimeout = const Duration(seconds: 15);
  }

  /// Execute a request with bounded retries for transient GET failures.
  /// Authentication failures and non-idempotent POSTs are never retried.
  Future<Response> execute(FetchConfig config) async {
    final retryableMethod = config.method == HttpMethod.get;
    const delays = [
      Duration(milliseconds: 350),
      Duration(milliseconds: 900),
    ];
    for (var attempt = 0; ; attempt++) {
      try {
        return await _executeOnce(config);
      } on DioException catch (error) {
        if (!retryableMethod || attempt >= delays.length || !_isTransient(error)) {
          rethrow;
        }
        await Future<void>.delayed(_retryDelay(error, attempt, delays));
      }
    }
  }

  Duration _retryDelay(
    DioException error,
    int attempt,
    List<Duration> defaults,
  ) {
    if (error.response?.statusCode == 429) {
      final retryAfter = error.response?.headers.value('retry-after');
      final seconds = int.tryParse(retryAfter ?? '');
      if (seconds != null) {
        return Duration(seconds: seconds.clamp(1, 10).toInt());
      }
      return Duration(seconds: 2 + attempt * 2);
    }
    return defaults[attempt];
  }

  bool _isTransient(DioException error) {
    final status = error.response?.statusCode;
    if (status == 401 || status == 403) return false;
    if (status == 429) return true;
    if (status != null) return status >= 500;
    return error.type == DioExceptionType.connectionTimeout ||
        error.type == DioExceptionType.receiveTimeout ||
        error.type == DioExceptionType.sendTimeout ||
        error.type == DioExceptionType.connectionError;
  }

  Future<Response> _executeOnce(FetchConfig config) async {
    // Route through the WebView engine when the source requires it (e.g.
    // Cloudflare JA3-bound protection) and the platform supports it.
    if (_shouldUseWebView(config)) {
      return _executeViaWebView(config);
    }

    final options = Options(
      method: config.method == HttpMethod.get ? 'GET' : 'POST',
      headers: config.headers,
      receiveTimeout: config.timeout,
      sendTimeout: config.timeout,
      extra: config.extra,
      responseType: config.responseType,
    );

    return _dio.request(
      config.url,
      data: config.body,
      queryParameters: config.queryParameters,
      options: options,
    );
  }

  bool _shouldUseWebView(FetchConfig config) {
    final fetcher = _webViewFetcher;
    if (fetcher == null || !fetcher.isSupported) return false;
    final extra = config.extra;
    if (extra == null) return false;
    return extra['useWebViewFetch'] == true &&
        (extra['cloudflareUrl'] is String);
  }

  Future<Response> _executeViaWebView(FetchConfig config) async {
    final fetcher = _webViewFetcher!;
    final extra = config.extra!;
    final sourceId = (extra['sourceId'] as String?) ?? '';
    final cloudflareUrl = extra['cloudflareUrl'] as String;

    // Build the fully-resolved URL including query parameters so the WebView
    // fetch hits the same endpoint Dio would have.
    final resolvedUrl = _resolveUrl(config);

    final headers = <String, String>{};
    config.headers?.forEach((k, v) {
      // The WebView sets its own User-Agent/Referer/Cookie via the page
      // context; forbidden fetch headers are dropped by the browser anyway.
      headers[k] = v.toString();
    });

    final userAgent = headers['User-Agent'] ?? headers['user-agent'];

    final wantsBytes = config.responseType == ResponseType.bytes;

    // Sources whose Cloudflare re-challenges in-page fetch (even from a
    // passed-challenge page context) opt into navigation render mode, where the
    // WebView loads the target URL as a top-level document and returns its
    // rendered HTML. Binary responses always use in-page fetch.
    final renderMode = !wantsBytes && extra['renderMode'] == true;

    final result = await fetcher.fetch(
      sourceId: sourceId,
      cloudflareUrl: cloudflareUrl,
      url: resolvedUrl,
      method: config.method == HttpMethod.get ? 'GET' : 'POST',
      headers: headers,
      body: config.body?.toString(),
      userAgent: userAgent,
      binary: wantsBytes,
      renderMode: renderMode,
      timeout: config.timeout ?? const Duration(seconds: 30),
    );

    final requestOptions = RequestOptions(
      path: resolvedUrl,
      method: config.method == HttpMethod.get ? 'GET' : 'POST',
      extra: extra,
      responseType: config.responseType,
    );

    dynamic data;
    if (wantsBytes) {
      data = Uint8List.fromList(result.bytes ?? const <int>[]);
    } else if (config.responseType == ResponseType.json) {
      // Leave as string; callers in this project parse strings themselves.
      data = result.body;
    } else {
      data = result.body;
    }

    final response = Response(
      requestOptions: requestOptions,
      statusCode: result.statusCode,
      data: data,
      headers: Headers.fromMap({
        if (result.contentType != null)
          Headers.contentTypeHeader: [result.contentType!],
      }),
    );

    // WebView-mediated requests bypass Dio's interceptor chain. Detect
    // Cloudflare challenge HTML here as well, including HTTP 200 interstitials,
    // so the UI receives the same typed error instead of a JSON parse failure.
    if (_isCloudflareChallenge(
          result.body ?? '',
          result.contentType ?? '',
        ) ||
        (result.statusCode == 403 && extra['needsCloudflare'] == true)) {
      throw DioException(
        requestOptions: requestOptions,
        response: response,
        type: DioExceptionType.unknown,
        error: CloudflareException(
          sourceId: sourceId,
          url: resolvedUrl,
        ),
      );
    }

    // Preserve Dio's error semantics so interceptors (e.g. Cloudflare
    // detection) and callers see non-2xx as failures.
    if (result.statusCode < 200 || result.statusCode >= 400) {
      throw DioException(
        requestOptions: requestOptions,
        response: response,
        type: DioExceptionType.badResponse,
        message: 'WebView fetch returned status ${result.statusCode}',
      );
    }

    return response;
  }

  bool _isCloudflareChallenge(String body, String contentType) {
    if (body.isEmpty) return false;
    final lower = body.toLowerCase();
    final isHtml = contentType.toLowerCase().contains('text/html') ||
        lower.contains('<html');
    if (!isHtml) return false;
    return lower.contains('challenges.cloudflare.com') ||
        lower.contains('cf-browser-verification') ||
        lower.contains('cf_chl_opt') ||
        lower.contains('cf-turnstile') ||
        lower.contains('cf-ray') ||
        RegExp(
          r'<title[^>]*>\s*(just a moment|attention required|403 forbidden)',
          caseSensitive: false,
        ).hasMatch(body);
  }

  String _resolveUrl(FetchConfig config) {
    final qp = config.queryParameters;
    if (qp == null || qp.isEmpty) return config.url;
    final uri = Uri.parse(config.url);
    // Preserve repeated query keys already present in the URL (e.g.
    // `includes[]=cover_art&includes[]=author`). `Uri.queryParameters` collapses
    // duplicate keys to a single value, so use `queryParametersAll` and merge the
    // extra params on top without dropping the existing multi-values.
    final merged = <String, List<String>>{
      for (final entry in uri.queryParametersAll.entries)
        entry.key: List<String>.from(entry.value),
    };
    qp.forEach((k, v) {
      merged[k] = [v.toString()];
    });
    return uri.replace(queryParameters: merged).toString();
  }

  /// Add an interceptor
  void addInterceptor(Interceptor interceptor) {
    _dio.interceptors.add(interceptor);
  }

  /// Get the underlying Dio instance (for testing)
  Dio get dio => _dio;
}
