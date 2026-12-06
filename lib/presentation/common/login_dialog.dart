import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get_it/get_it.dart';
import 'package:dio/dio.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:comic_reader/data/local/auth_store.dart';
import 'package:comic_reader/core/models/fetch_config.dart';
import 'package:comic_reader/data/remote/http_client.dart';
import 'package:comic_reader/data/sources/manga_source.dart';
import 'package:comic_reader/data/sources/pica_comic.dart';

/// Attempts auto-login for [source] using its built-in credentials.
/// Returns true if login succeeded (or the source was already authenticated).
/// Returns false immediately (without any network call) if [source] does
/// not support auto-login.
Future<bool> tryAutoLogin(MangaSource source) async {
  try {
    if (!source.supportsAutoLogin) return false;
    if (source.isAuthenticated) return true;

    final email = source.autoLoginEmail;
    final password = source.autoLoginPassword;
    if (email == null || password == null) return false;

    final httpClient = GetIt.instance<HttpClient>();
    final config = source.buildSignInRequest(email, password);
    final response = await httpClient.execute(config);
    final data = source.parseSignIn(response.data);
    if (data == null) return false;

    source.syncExtraData(data);
    final authStore = GetIt.instance<AuthStore>();
    await authStore.saveExtra(source.id, data);

    if (source is PicaComic) {
      final token = data['token'] as String?;
      if (token != null) await _registerProxyToken(token);
    }
    return true;
  } catch (e, st) {
    debugPrint('[login] 自动登录失败 source=${source.id}: $e\n$st');
    return false;
  }
}

/// Attempts to refresh [source]'s session if it reports
/// [MangaSource.needsSessionRefresh]. Returns true if no refresh was needed
/// or the refresh succeeded; false if a refresh was needed but failed.
Future<bool> tryRefreshSession(MangaSource source) async {
  if (!source.needsSessionRefresh) return true;
  try {
    final httpClient = GetIt.instance<HttpClient>();
    final config = source.buildRefreshRequest();
    final response = await httpClient.execute(config);
    final data = source.parseRefresh(response.data);
    if (data == null) return false;

    source.syncExtraData(data);
    final authStore = GetIt.instance<AuthStore>();
    await authStore.saveExtra(source.id, data);
    return true;
  } catch (e, st) {
    debugPrint('[login] 刷新会话失败 source=${source.id}: $e\n$st');
    return false;
  }
}

/// Shows a generic email/password login dialog for [source].
/// Returns true if login succeeded, false/null otherwise.
Future<bool?> showLoginDialog(BuildContext context, MangaSource source) {
  return showDialog<bool>(
    context: context,
    builder: (ctx) => _LoginDialog(source: source),
  );
}

class _LoginDialog extends StatefulWidget {
  final MangaSource source;
  const _LoginDialog({required this.source});

  @override
  State<_LoginDialog> createState() => _LoginDialogState();
}

class _LoginDialogState extends State<_LoginDialog> {
  late final TextEditingController _emailController = TextEditingController(
    text: widget.source.autoLoginEmail ?? '',
  );
  late final TextEditingController _passwordController = TextEditingController(
    text: widget.source.autoLoginPassword ?? '',
  );
  bool _loading = false;
  String? _error;
  bool _obscurePassword = true;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    final email = _emailController.text.trim();
    final password = _passwordController.text;

    if (email.isEmpty || password.isEmpty) {
      setState(() => _error = '请输入邮箱和密码');
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final source = widget.source;
      final httpClient = GetIt.instance<HttpClient>();
      final config = source.buildSignInRequest(email, password);
      final response = await httpClient.execute(config);

      final data = source.parseSignIn(response.data);
      if (data != null) {
        source.syncExtraData(data);
        final authStore = GetIt.instance<AuthStore>();
        await authStore.saveExtra(source.id, data);

        if (source is PicaComic) {
          final token = data['token'] as String?;
          if (token != null) await _registerProxyToken(token);
        }

        if (mounted) {
          Navigator.of(context).pop(true);
        }
      } else {
        debugPrint('[login] 登录响应解析为空 source=${source.id}');
        if (!mounted) return;
        setState(() {
          _loading = false;
          _error = '登录失败，请检查账号密码';
        });
      }
    } catch (e, st) {
      debugPrint('[login] 手动登录失败 source=${widget.source.id}: $e\n$st');
      final msg = e.toString();
      String errorText;
      if (msg.contains('1004') ||
          msg.contains('invalid email') ||
          msg.contains('invalid_credentials') ||
          msg.contains('Invalid login credentials')) {
        errorText = '邮箱或密码错误';
      } else if (msg.contains('timeout') || msg.contains('SocketException')) {
        errorText = '网络连接失败，请检查代理设置';
      } else {
        errorText = '登录失败: ${msg.length > 80 ? msg.substring(0, 80) : msg}';
      }
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = errorText;
      });
    }
  }

  Future<void> _openCookieEditor() async {
    final source = widget.source;
    final controller = TextEditingController(
      text: GetIt.instance<AuthStore>().getCookie(source.id) ?? '',
    );
    var checking = false;
    String? message;
    try {
      final saved = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (dialogContext, setDialogState) => AlertDialog(
            title: Text('${source.name} Cookie 登录'),
            content: SizedBox(
              width: 360,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    '粘贴你本人在该网站登录后，从浏览器开发者工具或 Cookie 管理器复制的 Cookie 请求头。Cookie 会保存在平台安全存储中，不会写入普通备份或日志（Web 平台仅使用加密本地存储）。请勿粘贴他人的会话信息。',
                    style: TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: controller,
                    minLines: 3,
                    maxLines: 6,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: const InputDecoration(
                      labelText: 'Cookie 请求头',
                      hintText: 'name=value; another=value',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  if (message != null) ...[
                    const SizedBox(height: 10),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(message!, style: const TextStyle(fontSize: 12)),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: checking ? null : () async {
                  final confirmed = await showDialog<bool>(
                    context: dialogContext,
                    builder: (confirmContext) => AlertDialog(
                      title: const Text('清除 Cookie？'),
                      content: const Text('将删除此来源保存的 Cookie，并停止在请求中发送它。其他登录令牌不会被删除。'),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(confirmContext, false), child: const Text('取消')),
                        FilledButton(onPressed: () => Navigator.pop(confirmContext, true), child: const Text('清除')),
                      ],
                    ),
                  );
                  if (confirmed == true) {
                    await GetIt.instance<AuthStore>().clearCookie(source.id);
                    source.clearCookie();
                    controller.clear();
                    setDialogState(() => message = '已清除该来源的 Cookie。');
                  }
                },
                child: const Text('清除 Cookie'),
              ),
              TextButton(
                onPressed: checking ? null : () => Navigator.pop(dialogContext, false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: checking ? null : () async {
                  final cookie = controller.text.trim();
                  if (cookie.isEmpty || cookie.length > 16000 ||
                      cookie.contains('\n') || cookie.contains('\r')) {
                    setDialogState(() => message = 'Cookie 为空、过长或包含换行，请检查复制内容。');
                    return;
                  }
                  setDialogState(() { checking = true; message = '正在安全保存并检查网站连通性…'; });
                  try {
                    final authStore = GetIt.instance<AuthStore>();
                    await authStore.saveExtra(source.id, {'cookie': cookie});
                    source.syncExtraData({'cookie': cookie});
                    final href = source.href;
                    if (href == null || href.isEmpty) {
                      if (dialogContext.mounted) Navigator.pop(dialogContext, true);
                      return;
                    }
                    final response = await GetIt.instance<HttpClient>().execute(
                      FetchConfig(
                        url: href,
                        headers: {
                          'Cookie': cookie,
                          if (source.userAgent != null) 'User-Agent': source.userAgent!,
                        },
                        timeout: const Duration(seconds: 15),
                      ),
                    );
                    setDialogState(() {
                      checking = false;
                      message = '网站已响应（HTTP ${response.statusCode}）。这只能确认网络可达，不代表 Cookie 一定有效。';
                    });
                    await Future<void>.delayed(const Duration(milliseconds: 900));
                    if (dialogContext.mounted) Navigator.pop(dialogContext, true);
                  } catch (e) {
                    setDialogState(() {
                      checking = false;
                      final raw = e.toString().toLowerCase();
                      message = raw.contains('401') || raw.contains('403')
                          ? '网站拒绝了请求（401/403）。Cookie 可能失效，或该站点需要额外验证。'
                          : raw.contains('timeout') || raw.contains('socket')
                              ? '网络连接超时/失败。Cookie 无法修复 DNS、代理或线路延迟问题。'
                              : '已保存 Cookie，但连通性检查失败。请检查网络或稍后重试。';
                    });
                  }
                },
                child: checking
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Text('保存并检查'),
              ),
            ],
          ),
        ),
      );
      if (saved == true && mounted) Navigator.of(context).pop(true);
    } finally {
      controller.dispose();
    }
  }

  Future<void> _openRegisterPage() async {
    final url = widget.source.registerUrl;
    if (url == null) return;

    // Drop any stale message (e.g. a previous failed login) so whatever this
    // flow ends up showing is the only thing left on screen.
    if (_error != null) setState(() => _error = null);

    var opened = false;
    try {
      opened = await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      );
    } catch (e) {
      debugPrint('[login] 打开注册页失败 url=$url: $e');
      opened = false;
    }
    if (opened) return;

    // No browser available (or the platform refused). Hand the user the URL
    // instead of dead-ending. Uses the dialog's own inline error text rather
    // than a SnackBar: this AlertDialog sits in the Navigator overlay, above
    // the Scaffold that ScaffoldMessenger would render the SnackBar into.
    // The clipboard can refuse too (e.g. web without transient user activation,
    // or Linux with no clipboard service), so fall back to showing the raw URL.
    try {
      await Clipboard.setData(ClipboardData(text: url));
      if (!mounted) return;
      setState(() => _error = '无法打开浏览器，注册链接已复制到剪贴板');
    } catch (e) {
      debugPrint('[login] 复制注册链接到剪贴板失败: $e');
      if (!mounted) return;
      setState(() => _error = '无法打开浏览器，请手动访问 $url');
    }
  }

  @override
  Widget build(BuildContext context) {
    final source = widget.source;
    return AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.login, color: Colors.deepPurple),
          const SizedBox(width: 8),
          Text('${source.name} 登录'),
        ],
      ),
      content: SizedBox(
        width: 320,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              source.loginDescription ?? '使用账号登录后即可浏览',
              style: const TextStyle(fontSize: 13, color: Colors.grey),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _emailController,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(
                labelText: '邮箱',
                prefixIcon: Icon(Icons.email_outlined),
                border: OutlineInputBorder(),
              ),
              enabled: !_loading,
              onSubmitted: (_) => _login(),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _passwordController,
              obscureText: _obscurePassword,
              decoration: InputDecoration(
                labelText: '密码',
                prefixIcon: const Icon(Icons.lock_outlined),
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  icon: Icon(
                    _obscurePassword ? Icons.visibility_off : Icons.visibility,
                  ),
                  onPressed: () {
                    setState(() => _obscurePassword = !_obscurePassword);
                  },
                ),
              ),
              enabled: !_loading,
              onSubmitted: (_) => _login(),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _loading ? null : _openCookieEditor,
                icon: const Icon(Icons.key, size: 16),
                label: const Text('使用 Cookie / 已有网页登录状态'),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  visualDensity: VisualDensity.compact,
                ),
              ),
            ),
            if (source.registerUrl != null) ...[
              const SizedBox(height: 4),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _loading ? null : _openRegisterPage,
                  icon: const Icon(Icons.open_in_new, size: 16),
                  label: const Text('还没有账号？去注册'),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    visualDensity: VisualDensity.compact,
                  ),
                ),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                style: const TextStyle(color: Colors.red, fontSize: 13),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _loading ? null : () => Navigator.of(context).pop(false),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _loading ? null : _login,
          child: _loading
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('登录'),
        ),
      ],
    );
  }
}

/// Register PICA auth token with CORS proxy so CDN images can be served.
/// Only needed on web platform. No-op for other sources.
Future<void> _registerProxyToken(String token) async {
  if (!kIsWeb) return;
  try {
    await Dio().post(
      'http://localhost:9090/__host_token',
      data: {
        'host': 'picacomic.com',
        'token': token,
        'header': 'Authorization',
      },
    );
  } catch (e) {
    debugPrint('[login] 向 CORS 代理注册 PICA token 失败: $e');
    // Non-critical: images will fail but app still works
  }
}
