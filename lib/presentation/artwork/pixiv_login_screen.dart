import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:comic_reader/data/auth/pixiv_auth_service.dart';

/// Pixiv OAuth runs in the device's default browser. Pixiv returns through its
/// `pixiv://account/login` callback, which is handled by AppLinks in main.dart.
class PixivLoginScreen extends StatefulWidget {
  const PixivLoginScreen({super.key});

  @override
  State<PixivLoginScreen> createState() => _PixivLoginScreenState();
}

class _PixivLoginScreenState extends State<PixivLoginScreen> {
  final PixivAuthService _auth = GetIt.instance<PixivAuthService>();
  final TextEditingController _callbackController = TextEditingController();
  StreamSubscription<PixivOAuthCallbackResult>? _callbackSubscription;

  PixivLoginSession? _session;
  String? _error;
  bool _loading = true;
  bool _openingBrowser = false;
  bool _exchanging = false;
  bool _browserOpened = false;

  @override
  void initState() {
    super.initState();
    _callbackSubscription = _auth.oauthCallbackEvents.listen(_onOAuthResult);
    _initializeAndOpenBrowser();
  }

  @override
  void dispose() {
    _callbackSubscription?.cancel();
    _callbackController.dispose();
    super.dispose();
  }

  void _onOAuthResult(PixivOAuthCallbackResult result) {
    if (!mounted) return;
    if (result.isSuccess) {
      setState(() {
        _exchanging = false;
        _error = null;
      });
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _exchanging = false;
      _error = result.message;
    });
  }

  Future<void> _initializeAndOpenBrowser() async {
    setState(() {
      _loading = true;
      _openingBrowser = false;
      _browserOpened = false;
      _exchanging = false;
      _error = null;
      _session = null;
    });

    try {
      final session = _auth.createLoginSession();
      // The verifier must survive while the user is outside the app in the
      // browser, including an Android activity/process recreation.
      await _auth.savePendingLoginSession(session);
      if (!mounted) return;
      setState(() {
        _session = session;
        _loading = false;
      });
      await _openDefaultBrowser();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '无法准备 Pixiv OAuth 登录，请检查设备安全存储状态。';
      });
    }
  }

  Future<void> _openDefaultBrowser() async {
    final session = _session;
    if (session == null || _openingBrowser) return;

    setState(() {
      _openingBrowser = true;
      _error = null;
    });
    try {
      final launched = await launchUrl(
        session.loginUri,
        mode: LaunchMode.externalApplication,
      );
      if (!mounted) return;
      setState(() {
        _openingBrowser = false;
        _browserOpened = launched;
        if (!launched) {
          _error = '无法调用系统默认浏览器。请确认设备已安装并启用浏览器。';
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _openingBrowser = false;
        _browserOpened = false;
        _error = '打开系统默认浏览器失败，请检查 Android 的默认浏览器设置。';
      });
    }
  }

  Future<void> _completeManually() async {
    final raw = _callbackController.text.trim();
    if (raw.isEmpty) {
      setState(() => _error = '请粘贴 Pixiv 回调链接或授权码。');
      return;
    }

    Uri callbackUri;
    final parsed = Uri.tryParse(raw);
    if (parsed != null && parsed.hasScheme && parsed.queryParameters.containsKey('code')) {
      callbackUri = parsed;
    } else if (raw.contains('code=')) {
      // Accept a copied query fragment such as `state=...&code=...`.
      callbackUri = Uri.https(
        'app-api.pixiv.net',
        '/web/v1/users/auth/pixiv/callback',
        Uri.splitQueryString(raw),
      );
    } else {
      // Some browsers or callback handlers expose only the short-lived code.
      callbackUri = Uri.https(
        'app-api.pixiv.net',
        '/web/v1/users/auth/pixiv/callback',
        {'code': raw},
      );
    }

    setState(() {
      _exchanging = true;
      _error = null;
    });
    final result = await _auth.handleExternalOAuthCallback(callbackUri);
    if (!mounted) return;
    if (result == null) {
      setState(() {
        _exchanging = false;
        _error = '这不是有效的 Pixiv OAuth 回调链接。请粘贴完整回调网址或授权码。';
      });
    }
    // The auth service emits the result to _onOAuthResult.
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Pixiv OAuth 登录')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(20),
              children: [
                const SizedBox(height: 20),
                const Icon(Icons.open_in_browser, size: 56),
                const SizedBox(height: 16),
                Text(
                  '使用系统默认浏览器登录 Pixiv',
                  style: Theme.of(context).textTheme.titleLarge,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                Text(
                  '登录页面将在 Chrome 或你设置的默认浏览器中打开。完成 Pixiv 登录后，系统会通过回调链接自动切回 IllustrationHub，并完成 OAuth 令牌授权。',
                  style: Theme.of(context).textTheme.bodyMedium,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 20),
                if (_browserOpened)
                  const Card(
                    child: Padding(
                      padding: EdgeInsets.all(14),
                      child: Row(
                        children: [
                          Icon(Icons.check_circle_outline, color: Colors.green),
                          SizedBox(width: 10),
                          Expanded(
                            child: Text('已在系统默认浏览器打开 Pixiv，等待登录完成后自动返回。'),
                          ),
                        ],
                      ),
                    ),
                  ),
                if (_exchanging) ...[
                  const LinearProgressIndicator(),
                  const SizedBox(height: 12),
                  const Text('正在安全交换 Pixiv OAuth 令牌…', textAlign: TextAlign.center),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  MaterialBanner(
                    content: Text(_error!),
                    actions: [
                      TextButton(
                        onPressed: () => setState(() => _error = null),
                        child: const Text('关闭'),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 18),
                FilledButton.icon(
                  onPressed: _openingBrowser || _exchanging ? null : _openDefaultBrowser,
                  icon: _openingBrowser
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.open_in_new),
                  label: Text(_browserOpened ? '重新打开默认浏览器' : '打开默认浏览器登录'),
                ),
                const SizedBox(height: 22),
                const Divider(),
                const SizedBox(height: 12),
                Text(
                  '自动返回失败时的备用方式',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 6),
                Text(
                  '如果系统弹出应用选择窗口，请选择 IllustrationHub。若回调被其他应用接管，可在这里粘贴 Pixiv 回调链接或授权码。',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _callbackController,
                  minLines: 1,
                  maxLines: 3,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: const InputDecoration(
                    labelText: '回调链接 / 授权码',
                    hintText: 'pixiv://account/login?code=…',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: _exchanging ? null : _completeManually,
                  icon: const Icon(Icons.login),
                  label: const Text('手动完成授权'),
                ),
                const SizedBox(height: 14),
                Text(
                  '安全提示：PKCE 验证密钥只保存在本机安全存储中；应用不会读取或记录你的 Pixiv 密码。',
                  style: Theme.of(context).textTheme.bodySmall,
                  textAlign: TextAlign.center,
                ),
              ],
            ),
    );
  }
}
