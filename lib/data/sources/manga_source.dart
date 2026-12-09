import 'dart:typed_data';

import 'package:comic_reader/core/models/fetch_config.dart';
import 'package:comic_reader/domain/entities/entities.dart';


/// How a source can perform the detail-page tag search.
///
/// `unsupported` is the safe default: a normal title/keyword endpoint must not
/// be presented as a true tag search. `nativeAnd` means the source query syntax
/// supports a multi-tag AND expression in one request. `perTagIntersection`
/// means the source indexes tags, but each tag must be queried separately and
/// the returned work IDs intersected by the search coordinator.
enum DetailTagSearchMode {
  unsupported,
  nativeAnd,
  perTagIntersection,
}

/// Abstract base class for all manga source plugins.
/// Each plugin must implement prepare*/parse* method pairs.
abstract class MangaSource {
  /// Unique identifier for this source
  String get id;

  /// Human-readable name
  String get name;

  /// Short name for UI constraints
  String get shortName;

  /// Description of this source
  String? get description;

  /// Quality/reliability score (0-5)
  double get score;

  /// Source website URL
  String? get href;

  /// Custom user agent for requests
  String? get userAgent => null;

  /// Default headers for all requests from this source
  Map<String, String>? get defaultHeaders => null;

  /// Whether this source is disabled
  bool get disabled => false;

  /// Called before repository operations. Sources with expiring sessions may refresh here.
  Future<void> ensureReady() async {}

  /// Tag-search capability used by detail-page tag chips.
  /// The default is deliberately conservative; title-only sources must opt in.
  DetailTagSearchMode get detailTagSearchMode =>
      DetailTagSearchMode.unsupported;

  /// Extra source-specific request filters for detail-page tag searches.
  /// For example, some sites require explicitly selecting `field=tags`.
  Map<String, String> get detailTagSearchFilters => const {};

  /// Optional source-native query term for one canonical Chinese label.
  /// Return null to use the normal dictionary / original-term path. This is
  /// useful for sources whose tag index is English-only.
  String? detailTagQueryTerm(String tag) => null;

  /// Whether this source can represent one selected canonical tag in its
  /// native tag/category index. Category-based adapters may support only a
  /// finite set of mapped labels and override this method.
  bool supportsDetailTagSearchTerm(String tag) =>
      detailTagSearchMode != DetailTagSearchMode.unsupported;

  /// Content types provided by this source. Existing adapters default to manga;
  /// illustration adapters override this with `{WorkType.illustration}`.
  Set<WorkType> get supportedWorkTypes => const {WorkType.manga};

  /// Whether this source requires a proxy/VPN (科学上网) to access
  bool get needsProxy => false;

  /// Whether this source contains adult (18+) content.
  /// Adult sources are hidden from discovery/search pickers until the user
  /// explicitly enables the 18+ unlock switch in settings.
  bool get isAdult => false;

  /// First page number for this source (most sources use 1, some use 0)
  int get firstPage => 1;

  /// Rate limiting delay between batch requests (ms)
  int get batchDelay => 1500;

  /// Discovery page filter options
  List<FilterOption> get discoveryFilters => const [];

  /// Search page filter options
  List<FilterOption> get searchFilters => const [];

  /// JavaScript to inject in WebView after page loads.
  /// Should call window.flutter_inappwebview.callHandler('onData', data)
  /// with extracted cookie/token data.
  /// Return null if this source doesn't need WebView verification.
  String? get injectedJavaScript => null;

  /// Cloudflare challenge page title(s) to detect.
  List<String> get cloudflarePageTitles => const ['Just a moment...'];

  /// Whether this source requires Cloudflare verification.
  bool get needsCloudflare => false;

  /// Whether HTTP requests for this source must be sent through the on-device
  /// WebView engine (via a headless InAppWebView) instead of Dio.
  ///
  /// This is required for sites protected by Cloudflare's TLS/JA3 fingerprint
  /// binding: `cf_clearance` cookies are bound to the browser's TLS fingerprint,
  /// so a Dio request (Dart/BoringSSL) is rejected even with a valid cookie.
  /// Routing through the WebView reuses the real WebKit/Chromium TLS fingerprint
  /// and the already-passed CF session.
  ///
  /// Native-only. On web this flag is ignored (falls back to Dio/CORS proxy).
  bool get usesWebViewFetch => false;

  /// Whether image loading on web should bypass CORS proxy and use a raw
  /// HTML <img> element. Useful when the image CDN has Cloudflare protection
  /// that requires browser cookies (which the CORS proxy cannot provide).
  /// The user must have passed the CF challenge in the same browser session.
  bool get webDirectImage => false;

  /// URL to open for Cloudflare verification.
  /// Override when the CF-protected domain differs from [href].
  /// Returns null to use [href] as default.
  String? get cloudflareUrl => null;

  /// Whether raw image bytes downloaded from this source need a per-source
  /// transform (typically decryption) before they can be decoded or cached.
  ///
  /// Some sites store their images encrypted at rest and decrypt them in the
  /// browser with JavaScript: the HTTP response is a normal 200 with an image
  /// `Content-Type`, but the body is ciphertext, so an image decoder fails with
  /// "Invalid image data". Set this to true and override [transformImageBytes]
  /// to port that decryption step.
  ///
  /// This is orthogonal to [ChapterImage.scrambleType]: scrambling is applied
  /// to the *decoded* image (by repainting tiles), whereas this hook operates on
  /// the raw bytes before any decoding happens.
  bool get transformsImageBytes => false;

  /// Transforms raw downloaded image bytes. Defaults to the identity function.
  ///
  /// Only called when [transformsImageBytes] is true. Applies to covers,
  /// chapter pages, downloaded chapters, and save-to-gallery alike.
  ///
  /// Implementations MUST be:
  ///  * **idempotent** — they may be handed already-transformed bytes, so they
  ///    should detect that case and return the input unchanged; and
  ///  * **total** — they must never throw. Return [bytes] unchanged when the
  ///    payload cannot be transformed, so the caller surfaces an ordinary image
  ///    error rather than crashing.
  Uint8List transformImageBytes(Uint8List bytes) => bytes;

  /// Extra headers from stored auth data (cookies, etc.)
  /// These are merged into every request's headers.
  final Map<String, String> _extraHeaders = {};

  /// Get current extra headers (includes auth cookies)
  Map<String, String> get extraHeaders => _extraHeaders;

  /// Receive auth data from WebView (cookie, token, userAgent).
  /// Override to customize how data is applied.
  void syncExtraData(Map<String, dynamic> data) {
    final cookie = data['cookie'] as String?;
    if (cookie != null && cookie.isNotEmpty) {
      _extraHeaders['Cookie'] = cookie;
    }
    final userAgent = data['userAgent'] as String?;
    if (userAgent != null && userAgent.isNotEmpty) {
      _extraHeaders['User-Agent'] = userAgent;
    }
  }

  /// Remove only the manually supplied browser cookie without clearing
  /// unrelated access tokens or user-agent metadata.
  void clearCookie() {
    _extraHeaders.remove('Cookie');
  }

  /// Clear stored auth/extra headers
  void clearExtraData() {
    _extraHeaders.clear();
  }

  /// Whether this source requires login (email/password) instead of WebView.
  bool get requiresLogin => false;

  /// Whether a manually supplied browser cookie is available. This is not
  /// proof that the cookie is still valid; it only avoids repeatedly blocking
  /// the user before a source request can test the session.
  bool get hasCookie => (_extraHeaders['Cookie'] ?? '').isNotEmpty;

  /// Whether this source currently has valid auth data.
  bool get isAuthenticated => false;

  /// Whether this source can silently auto-login with built-in test
  /// credentials (e.g. PicaComic). Sources requiring the user's own account
  /// (e.g. HanabiManga) must leave this false and rely on the login dialog.
  bool get supportsAutoLogin => false;

  /// Built-in credentials for [supportsAutoLogin] sources. Null when not
  /// applicable.
  String? get autoLoginEmail => null;
  String? get autoLoginPassword => null;

  /// Optional description shown above the email/password fields in the
  /// generic login dialog (see lib/presentation/common/login_dialog.dart).
  String? get loginDescription => null;

  /// Public sign-up page for this source. When non-null, the generic login
  /// dialog shows a "go register" entry that opens this URL in the user's
  /// external browser. Null means the source has no self-service
  /// registration to advertise.
  String? get registerUrl => null;

  /// Build the FetchConfig for signing in with email/password.
  /// Only relevant when [requiresLogin] is true.
  FetchConfig buildSignInRequest(String email, String password) {
    throw UnimplementedError('$id does not support login');
  }

  /// Parse a sign-in response into a data map to persist via
  /// [syncExtraData] and AuthStore.saveExtra. Return null on failed login.
  Map<String, dynamic>? parseSignIn(dynamic response) {
    throw UnimplementedError('$id does not support login');
  }

  /// Whether the current session needs a proactive refresh (e.g. an access
  /// token nearing expiry). Default false; override for sources with
  /// short-lived sessions (e.g. HanabiManga's Supabase session).
  bool get needsSessionRefresh => false;

  /// Build the FetchConfig for refreshing the current session.
  /// Only relevant when [needsSessionRefresh] can return true.
  FetchConfig buildRefreshRequest() {
    throw UnimplementedError('$id does not support session refresh');
  }

  /// Parse a refresh response. Defaults to [parseSignIn] since most refresh
  /// endpoints return the same shape as sign-in.
  Map<String, dynamic>? parseRefresh(dynamic response) => parseSignIn(response);

  /// Build PluginInfo from this source
  PluginInfo get info => PluginInfo(
    id: id,
    name: name,
    shortName: shortName,
    description: description,
    score: score,
    href: href,
    disabled: disabled,
    needsProxy: needsProxy,
    isAdult: isAdult,
    supportedWorkTypes: supportedWorkTypes,
  );

  // --- Discovery ---
  FetchConfig prepareDiscoveryFetch(int page, Map<String, String> filters);
  List<MangaSummary> parseDiscovery(dynamic response);

  // --- Search ---
  FetchConfig prepareSearchFetch(String keyword, int page, Map<String, String> filters);
  List<MangaSummary> parseSearch(dynamic response);

  // --- Manga Info ---
  FetchConfig prepareMangaInfoFetch(String mangaId);
  MangaDetail parseMangaInfo(dynamic response, String mangaId);

  // --- Chapter List ---
  FetchConfig? prepareChapterListFetch(String mangaId, int page);
  ChapterListResult parseChapterList(dynamic response, String mangaId);

  // --- Chapter Content ---
  FetchConfig prepareChapterFetch(String mangaId, String chapterId, int page, {dynamic extra});
  ChapterResult parseChapter(dynamic response, String mangaId, String chapterId, int page);

  /// Parse an image-resolution page (used by the E-Hentai-style indirection
  /// flow, i.e. when [parseChapter] returns empty images plus a `nextExtra`
  /// JSON list of page URLs).
  ///
  /// Default implementation returns `null`, meaning the framework falls back
  /// to extracting a single `<img id="img">` from each resolved page.
  ///
  /// Override this to return MULTIPLE images from a single resolved page
  /// (e.g. an AJAX endpoint that returns all chapter images at once).
  List<ChapterImage>? parseChapterImagePage(dynamic response) => null;

  /// Returns a public, browser-readable URL for the work detail page.
  ///
  /// The default implementation reuses the detail-fetch URL only when it looks
  /// like a normal GET webpage. API endpoints (JSON/JS/GraphQL, API hosts,
  /// and POST requests) are deliberately rejected so they are never shared as
  /// if they were public work pages. API-backed sources should override this
  /// method with their real website route.
  String? getMangaWebUrl(String mangaId) {
    try {
      final config = prepareMangaInfoFetch(mangaId);
      if (config.method != HttpMethod.get) return null;

      final uri = Uri.tryParse(config.url);
      if (uri == null ||
          !uri.hasScheme ||
          (uri.scheme != 'http' && uri.scheme != 'https') ||
          uri.host.isEmpty) {
        return null;
      }

      final host = uri.host.toLowerCase();
      final path = uri.path.toLowerCase();
      if (host.contains('api.') ||
          host.startsWith('api-') ||
          path.contains('/api/') ||
          path.contains('/graphql') ||
          path.endsWith('.json') ||
          path.endsWith('.js') ||
          path.endsWith('.nozomi')) {
        return null;
      }

      final query = <String, String>{
        ...uri.queryParameters,
      };
      for (final entry in config.queryParameters?.entries ??
          const <MapEntry<String, dynamic>>[]) {
        final value = entry.value;
        if (value == null || value is List || value is Map) continue;
        query[entry.key] = value.toString();
      }
      return uri.replace(queryParameters: query.isEmpty ? null : query).toString();
    } catch (_) {
      return null;
    }
  }

  /// Get the web URL for reading a chapter in browser.
  /// Default implementation uses the URL from prepareChapterFetch.
  /// Override in subclasses if the browser-readable URL differs from the API URL.
  String? getChapterWebUrl(String mangaId, String chapterId) {
    try {
      final config = prepareChapterFetch(mangaId, chapterId, 1);
      return config.url;
    } catch (_) {
      return null;
    }
  }
}
