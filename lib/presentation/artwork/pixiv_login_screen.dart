import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:get_it/get_it.dart';

import 'package:comic_reader/data/auth/pixiv_auth_service.dart';

/// Pixiv's own sign-in page is shown in an embedded browser. Credentials stay
/// on Pixiv; the app only receives the PKCE authorization code at the callback.
class PixivLoginScreen extends StatefulWidget {
  const PixivLoginScreen({super.key});

  @override
  State<PixivLoginScreen> createState() => _PixivLoginScreenState();
}

class _PixivLoginScreenState extends State<PixivLoginScreen> {
  final PixivAuthService _auth = GetIt.instance<PixivAuthService>();
  PixivLoginSession? _session;
  String? _error;
  bool _loading = true;
  bool _exchanging = false;
  bool _completed = false;
  double _progress = 0;

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  Future<void> _initialize() async {
    try {
      final session = _auth.createLoginSession();
      if (!mounted) return;
      setState(() {
        _session = session;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '无法启动 Pixiv 登录：$e';
      });
    }
  }

  Future<void> _handleUrl(Uri? uri) async {
    final session = _session;
    if (uri == null || session == null || _exchanging || _completed) return;
    if (uri.host != 'app-api.pixiv.net' ||
        uri.path != '/web/v1/users/auth/pixiv/callback') {
      return;
    }

    final code = uri.queryParameters['code'];
    final error = uri.queryParameters['error'];
    if (error != null || code == null || code.isEmpty) {
      if (!mounted) return;
      setState(() => _error = 'Pixiv 未返回授权码${error == null ? '' : '：$error'}');
      return;
    }
    final returnedState = uri.queryParameters['state'];
    if (returnedState != null && returnedState != session.state) {
      if (!mounted) return;
      setState(() => _error = '登录状态校验失败，请重新登录');
      return;
    }

    _exchanging = true;
    if (mounted) setState(() => _error = null);
    try {
      await _auth.exchangeAuthorizationCode(
        code: code,
        codeVerifier: session.codeVerifier,
      );
      _completed = true;
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      _exchanging = false;
      if (!mounted) return;
      setState(() => _error = 'Pixiv 授权换取令牌失败：$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Pixiv 登录'),
        actions: [
          IconButton(
            tooltip: '重新加载',
            onPressed: () {
              final url = session?.loginUri;
              if (url != null) {
                setState(() => _error = null);
                // A new PKCE verifier must be generated for a new login attempt.
                _initializeAndReload();
              }
            },
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null && session == null
              ? Center(child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(_error!, textAlign: TextAlign.center),
                ))
              : Column(
                  children: [
                    if (_progress < 1) LinearProgressIndicator(value: _progress),
                    if (_error != null)
                      MaterialBanner(
                        content: Text(_error!),
                        actions: [
                          TextButton(
                            onPressed: () => setState(() => _error = null),
                            child: const Text('关闭'),
                          ),
                        ],
                      ),
                    if (_exchanging)
                      const LinearProgressIndicator(),
                    Expanded(
                      child: InAppWebView(
                        key: ValueKey(session?.loginUri.toString()),
                        initialUrlRequest: URLRequest(
                          url: WebUri(session!.loginUri.toString()),
                        ),
                        initialSettings: InAppWebViewSettings(
                          javaScriptEnabled: true,
                          domStorageEnabled: true,
                          databaseEnabled: true,
                          sharedCookiesEnabled: true,
                          thirdPartyCookiesEnabled: true,
                          supportZoom: true,
                          allowsBackForwardNavigationGestures: true,
                        ),
                        onProgressChanged: (_, progress) {
                          if (mounted) setState(() => _progress = progress / 100);
                        },
                        onLoadStart: (_, url) => _handleUrl(url?.uriValue),
                        onUpdateVisitedHistory: (_, url, __) =>
                            _handleUrl(url?.uriValue),
                        shouldOverrideUrlLoading: (_, action) async {
                          final uri = action.request.url?.uriValue;
                          if (uri != null &&
                              uri.host == 'app-api.pixiv.net' &&
                              uri.path == '/web/v1/users/auth/pixiv/callback') {
                            await _handleUrl(uri);
                            return NavigationActionPolicy.CANCEL;
                          }
                          return NavigationActionPolicy.ALLOW;
                        },
                        onLoadStop: (controller, _) async {
                          final url = await controller.getUrl();
                          await _handleUrl(url?.uriValue);
                        },
                      ),
                    ),
                  ],
                ),
    );
  }

  Future<void> _initializeAndReload() async {
    setState(() {
      _loading = true;
      _progress = 0;
      _error = null;
      _session = null;
      _exchanging = false;
      _completed = false;
    });
    await _initialize();
  }
}
