import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:go_router/go_router.dart';

import 'package:comic_reader/app/router/routes.dart';
import 'package:comic_reader/data/local/auth_store.dart';
import 'package:comic_reader/data/sources/danbooru.dart';
import 'package:comic_reader/data/sources/source_registry.dart';

/// Danbooru client identity and browser-verification management.
/// The numeric user ID is public metadata required by Danbooru's API client
/// identification guidance; it is not an API key or password.
class DanbooruAccountScreen extends StatefulWidget {
  const DanbooruAccountScreen({super.key});

  @override
  State<DanbooruAccountScreen> createState() => _DanbooruAccountScreenState();
}

class _DanbooruAccountScreenState extends State<DanbooruAccountScreen> {
  final AuthStore _authStore = GetIt.instance<AuthStore>();
  final TextEditingController _userIdController = TextEditingController();

  bool _loading = true;
  bool _saving = false;
  String? _message;
  bool? _messageIsError;

  DanbooruSource? get _source =>
      GetIt.instance<SourceRegistry>().get(DanbooruSource.sourceId)
          as DanbooruSource?;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _userIdController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      await _authStore.init();
      final saved = _authStore.getExtra(DanbooruSource.sourceId)?['danbooruUserId'];
      if (!mounted) return;
      _userIdController.text = saved?.toString() ?? '';
      setState(() => _loading = false);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _message = '读取设置失败，请重新打开此页面。';
        _messageIsError = true;
      });
    }
  }

  Future<void> _save() async {
    final userId = _userIdController.text.trim();
    if (userId.isNotEmpty && !RegExp(r'^\d+$').hasMatch(userId)) {
      setState(() {
        _message = 'Danbooru 用户 ID 必须是纯数字。';
        _messageIsError = true;
      });
      return;
    }

    setState(() {
      _saving = true;
      _message = null;
      _messageIsError = null;
    });
    try {
      await _authStore.saveExtra(DanbooruSource.sourceId, {
        'danbooruUserId': userId,
      });
      _source?.syncExtraData({'danbooruUserId': userId});
      if (!mounted) return;
      setState(() {
        _saving = false;
        _message = userId.isEmpty
            ? '已清除用户 ID。搜索仍可尝试，但请求标识不完整。'
            : '用户 ID 已保存。后续 Danbooru API 请求将使用对应的客户端标识。';
        _messageIsError = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _message = '保存失败，请检查设备存储状态。';
        _messageIsError = true;
      });
    }
  }

  Future<void> _openVerification() async {
    await context.push<void>(AppRoutes.webviewPath(DanbooruSource.sourceId));
    if (!mounted) return;
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cookieSaved = _authStore.getCookie(DanbooruSource.sourceId)?.isNotEmpty == true;

    return Scaffold(
      appBar: AppBar(title: const Text('Danbooru API 设置')),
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
                            const Icon(Icons.badge_outlined),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text('API 客户端标识', style: theme.textTheme.titleMedium),
                            ),
                            Chip(
                              label: Text(
                                _userIdController.text.trim().isEmpty ? '未配置' : '已配置',
                              ),
                              visualDensity: VisualDensity.compact,
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Danbooru 官方 API 指南要求客户端使用唯一 User-Agent，并包含自己的 Danbooru 数字用户 ID。这里填写的是公开用户 ID，不是密码，也不是 API Key。',
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _userIdController,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Danbooru 用户 ID',
                            hintText: '例如 123456',
                            helperText: '打开个人资料页，网址 /users/ 后面的数字就是 ID。',
                            border: OutlineInputBorder(),
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: _saving ? null : _save,
                            icon: _saving
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  )
                                : const Icon(Icons.save_outlined),
                            label: const Text('保存用户 ID'),
                          ),
                        ),
                        if (_message != null) ...[
                          const SizedBox(height: 10),
                          Text(
                            _message!,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: _messageIsError == true
                                  ? theme.colorScheme.error
                                  : theme.colorScheme.primary,
                            ),
                          ),
                        ],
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
                            const Icon(Icons.shield_outlined),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text('Cloudflare 网页验证', style: theme.textTheme.titleMedium),
                            ),
                            Chip(
                              label: Text(cookieSaved ? '已保存会话' : '未保存会话'),
                              visualDensity: VisualDensity.compact,
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          '如果 API 仍然返回 Cloudflare 验证页，可以打开 Danbooru 网页，在应用内完成验证。通过后会保存该站点 Cookie，并供后续 WebView API 请求复用。验证是否成功由 Danbooru 实际响应决定。',
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: _openVerification,
                            icon: const Icon(Icons.open_in_browser),
                            label: const Text('打开 Danbooru 并完成验证'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '说明：填写用户 ID 不保证 Cloudflare 一定放行；它用于按 Danbooru 的 API 规范标识客户端。应用也会尝试使用设备 WebView 处理网站的浏览器验证。VPN、代理、IP 风险评分或站点策略仍可能影响访问。',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
    );
  }
}
