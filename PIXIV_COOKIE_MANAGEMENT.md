# Pixiv 双认证管理（1.4.1+16）

## 入口

设置 → 插件管理 → Pixiv → 登录管理。

## OAuth App API 授权

保留原来的 PKCE OAuth 登录流程，仍用于现有 Pixiv App API 搜索、排行榜、详情和令牌刷新。

## Pixiv 网页 Cookie

- 单独输入、保存、验证和清除网页 Cookie。
- 要求 Cookie 请求头包含非空 `PHPSESSID`。
- 使用 `flutter_secure_storage` 的独立键 `illustrationhub.pixiv.web_cookie` 保存。
- Cookie 不写入普通本地设置、普通备份或 HTTP 日志。
- 验证请求直接访问 `https://www.pixiv.net/ajax/user/extra`。
- 清除 Cookie 不会删除 OAuth 令牌；OAuth 登出也不会清除 Cookie。

Cookie 用于 Pixiv 网页 AJAX 会话，不替代当前已有的 App API OAuth 认证。
