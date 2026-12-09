import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:get_it/get_it.dart';
import 'package:go_router/go_router.dart';

import 'package:comic_reader/app/router/routes.dart';
import 'package:comic_reader/data/sources/source_registry.dart';
import 'package:comic_reader/presentation/common/login_dialog.dart';
import 'package:comic_reader/data/sources/pixiv.dart';
import 'package:comic_reader/data/sources/danbooru.dart';
import 'package:comic_reader/data/local/auth_store.dart';
import 'package:comic_reader/data/auth/pixiv_auth_service.dart';
import 'package:comic_reader/presentation/artwork/pixiv_account_screen.dart';
import 'package:comic_reader/presentation/artwork/danbooru_account_screen.dart';
import '../bloc/settings_cubit.dart';
import '../bloc/settings_state.dart';
import 'section_widgets.dart';

/// "插件管理" section (was `_SettingsView._buildPluginSection`).
class PluginSection extends StatelessWidget {
  const PluginSection({super.key, required this.state});

  final SettingsState state;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<SettingsCubit>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        buildSettingsSectionHeader('插件管理'),
        ...state.visiblePlugins.map((plugin) {
          final enabled = !state.disabledSources.contains(plugin.id);
          final pixivAuth = plugin.id == 'pixiv'
              ? GetIt.instance<PixivAuthService>()
              : null;
          final pixivLoggedIn = pixivAuth?.isAuthenticated == true;
          final pixivCookieSaved = pixivAuth?.hasWebCookie == true;
          final danbooruExtra = plugin.id == DanbooruSource.sourceId
              ? GetIt.instance<AuthStore>()
                  .getExtra(DanbooruSource.sourceId)
              : null;
          final danbooruUserId =
              danbooruExtra?['danbooruUserId']?.toString();
          final danbooruCookieSaved = plugin.id == DanbooruSource.sourceId &&
              (GetIt.instance<AuthStore>()
                      .getCookie(DanbooruSource.sourceId)
                      ?.isNotEmpty ==
                  true);
          return ListTile(
            title: Row(
              children: [
                Text(plugin.name),
                if (plugin.needsProxy)
                  const Padding(
                    padding: EdgeInsets.only(left: 6),
                    child: Icon(Icons.vpn_lock, color: Colors.blue, size: 16),
                  ),
                if (plugin.isAdult)
                  const Padding(
                    padding: EdgeInsets.only(left: 6),
                    child: Icon(Icons.eighteen_up_rating,
                        color: Colors.redAccent, size: 16),
                  ),
              ],
            ),
            subtitle: Text(
              '${plugin.description ?? ''} • 评分: ${plugin.score.toStringAsFixed(1)}'
              '${plugin.id == 'pixiv' ? ' • OAuth: ${pixivLoggedIn ? '已授权' : '未授权'} • Cookie: ${pixivCookieSaved ? '已保存' : '未配置'}' : ''}'
              '${plugin.id == 'danbooru' ? ' • 用户 ID: ${danbooruUserId == null || danbooruUserId.isEmpty ? '未配置' : danbooruUserId} • 网页会话: ${danbooruCookieSaved ? '已保存' : '未配置'}' : ''}',
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (plugin.href != null)
                  TextButton.icon(
                    onPressed: () => _navigateToVerify(context, plugin.id),
                    icon: const Icon(Icons.verified_user_outlined, size: 18),
                    label: Text(
                      plugin.id == 'pixiv'
                          ? '登录管理'
                          : plugin.id == 'danbooru'
                              ? 'API 设置'
                              : '验证',
                    ),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                  ),
                Switch(
                  value: enabled,
                  onChanged: (v) => cubit.toggleSource(plugin.id, v),
                ),
              ],
            ),
          );
        }),
        const Divider(),
      ],
    );
  }
}

void _navigateToVerify(BuildContext context, String sourceId) async {
  final registry = GetIt.instance<SourceRegistry>();
  final source = registry.get(sourceId);
  if (source is PixivSource) {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => const PixivAccountScreen()),
    );
    return;
  }
  if (source is DanbooruSource) {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => const DanbooruAccountScreen()),
    );
    return;
  }
  if (source != null && source.requiresLogin) {
    if (source.isAuthenticated && source.needsSessionRefresh) {
      // Already authenticated but the token is nearing expiry: proactively
      // refresh silently before showing the dialog below. A failed refresh
      // just falls through to the normal login flow, per design spec §3.3.
      await tryRefreshSession(source);
    }
    // Show login dialog for sources that need email/password
    if (context.mounted) showLoginDialog(context, source);
  } else {
    context.push(AppRoutes.webviewPath(sourceId));
  }
}
