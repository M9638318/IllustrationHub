import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';

import 'package:comic_reader/data/auth/pixiv_auth_service.dart';
import 'package:comic_reader/presentation/artwork/pixiv_login_screen.dart';

/// A single Pixiv account-management screen that keeps OAuth and website
/// Cookie sessions visibly separate.
class PixivAccountScreen extends StatefulWidget {
  const PixivAccountScreen({super.key});

  @override
  State<PixivAccountScreen> createState() => _PixivAccountScreenState();
}

class _PixivAccountScreenState extends State<PixivAccountScreen> {
  final PixivAuthService _auth = GetIt.instance<PixivAuthService>();
  final TextEditingController _cookieController = TextEditingController();

  bool _loading = true;
  bool _saving = false;
  bool _verifying = false;
  bool _showCookie = false;
  String? _cookieStatus;
  bool? _cookieStatusValid;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _cookieController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      await _auth.restore();
      if (!mounted) return;
      _cookieController.text = _auth.webCookie;
      setState(() => _loading = false);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _cookieStatus = '读取安全存储失败，请检查设备安全存储状态。';
        _cookieStatusValid = false;
      });
    }
  }

  Future<void> _openOAuthLogin() async {
    final result = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const PixivLoginScreen()),
    );
    if (!mounted) return;
    if (result == true) {
      setState(() {});
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pixiv OAuth 授权成功，Cookie 设置保持独立。')),
      );
    }
  }

  Future<void> _saveCookie() async {
    setState(() {
      _saving = true;
      _cookieStatus = null;
      _cookieStatusValid = null;
    });
    try {
      await _auth.saveWebCookie(_cookieController.text);
      if (!mounted) return;
      setState(() {
        _saving = false;
        _cookieController.text = _auth.webCookie;
        _cookieStatus = 'Cookie 已保存到设备安全存储。尚未验证是否有效。';
        _cookieStatusValid = null;
      });
    } on FormatException catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _cookieStatus = error.message.toString();
        _cookieStatusValid = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _cookieStatus = '保存失败，请检查设备安全存储权限。';
        _cookieStatusValid = false;
      });
    }
  }

  Future<void> _verifyCookie() async {
    setState(() {
      _verifying = true;
      _cookieStatus = '正在向 Pixiv 验证 Cookie…';
      _cookieStatusValid = null;
    });
    final result = await _auth.verifyWebCookie(cookie: _cookieController.text);
    if (!mounted) return;
    setState(() {
      _verifying = false;
      _cookieStatus = result.message;
      _cookieStatusValid = result.isValid;
    });
  }

  Future<void> _clearCookie() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('清除 Pixiv Cookie？'),
        content: const Text(
          '只会删除 Pixiv 网页 Cookie，不会退出或删除现有 OAuth 授权。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('清除 Cookie'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    try {
      await _auth.clearWebCookie();
      if (!mounted) return;
      _cookieController.clear();
      setState(() {
        _cookieStatus = 'Pixiv Cookie 已清除，OAuth 授权未受影响。';
        _cookieStatusValid = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _cookieStatus = '清除失败，请检查设备安全存储状态。';
        _cookieStatusValid = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final oauthReady = _auth.isAuthenticated;
    final cookieReady = _auth.hasWebCookie;

    return Scaffold(
      appBar: AppBar(title: const Text('Pixiv 登录管理')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.verified_user_outlined),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'OAuth App API 授权',
                                style: theme.textTheme.titleMedium,
                              ),
                            ),
                            _statusChip(oauthReady ? '已授权' : '未授权', oauthReady),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '用于现有 Pixiv 插画搜索、排行榜、作品详情和 App API 请求。',
                          style: theme.textTheme.bodySmall,
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: _openOAuthLogin,
                            icon: const Icon(Icons.open_in_browser),
                            label: Text(oauthReady ? '重新授权 OAuth' : '登录 Pixiv OAuth'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.key_outlined),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Pixiv 网页 Cookie',
                                style: theme.textTheme.titleMedium,
                              ),
                            ),
                            _statusChip(cookieReady ? '已保存' : '未配置', cookieReady),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '粘贴你本人已登录的 Pixiv 网页会话 Cookie。需要包含 PHPSESSID。',
                          style: theme.textTheme.bodySmall,
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _cookieController,
                          obscureText: !_showCookie,
                          autocorrect: false,
                          enableSuggestions: false,
                          keyboardType: TextInputType.visiblePassword,
                          textInputAction: TextInputAction.done,
                          onChanged: (_) {
                            if (_cookieStatus != null) {
                              setState(() {
                                _cookieStatus = null;
                                _cookieStatusValid = null;
                              });
                            }
                          },
                          decoration: InputDecoration(
                            labelText: 'Cookie 请求头内容',
                            hintText: 'PHPSESSID=…; device_token=…',
                            border: const OutlineInputBorder(),
                            suffixIcon: IconButton(
                              tooltip: _showCookie ? '隐藏 Cookie' : '显示 Cookie',
                              onPressed: () => setState(() => _showCookie = !_showCookie),
                              icon: Icon(
                                _showCookie ? Icons.visibility_off : Icons.visibility,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '可粘贴完整 Cookie 请求头，也可粘贴以 PHPSESSID 开头的 Cookie 值。内容只保存在本机安全存储中，不会写入普通备份或日志。验证时会直接发送给 pixiv.net。',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        if (_cookieStatus != null) ...[
                          const SizedBox(height: 12),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: (_cookieStatusValid == true
                                      ? Colors.green
                                      : _cookieStatusValid == false
                                          ? theme.colorScheme.error
                                          : theme.colorScheme.primary)
                                  .withValues(alpha: 0.10),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(
                                  _cookieStatusValid == true
                                      ? Icons.check_circle_outline
                                      : _cookieStatusValid == false
                                          ? Icons.error_outline
                                          : Icons.info_outline,
                                  size: 18,
                                ),
                                const SizedBox(width: 8),
                                Expanded(child: Text(_cookieStatus!)),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 14),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            FilledButton.icon(
                              onPressed: _saving || _verifying ? null : _saveCookie,
                              icon: _saving
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(strokeWidth: 2),
                                    )
                                  : const Icon(Icons.save_outlined),
                              label: const Text('保存 Cookie'),
                            ),
                            OutlinedButton.icon(
                              onPressed: _saving || _verifying ? null : _verifyCookie,
                              icon: _verifying
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(strokeWidth: 2),
                                    )
                                  : const Icon(Icons.wifi_tethering),
                              label: const Text('验证 Cookie'),
                            ),
                            if (cookieReady)
                              TextButton.icon(
                                onPressed: _saving || _verifying ? null : _clearCookie,
                                icon: const Icon(Icons.delete_outline),
                                label: const Text('清除'),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '注意：Cookie 和 OAuth 是两套独立认证。现有 Pixiv App API 搜索与作品接口仍由 OAuth 授权；Cookie 用于 Pixiv 网页 AJAX 会话验证及网页接口，不会自动替代 OAuth。Cookie 过期后需要从自己已登录的浏览器重新复制。',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              ],
            ),
    );
  }

  Widget _statusChip(String label, bool active) {
    final color = active ? Colors.green : Theme.of(context).colorScheme.outline;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
