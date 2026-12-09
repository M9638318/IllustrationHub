# IllustrationHub Windows 桌面版适配（1.4.1+24）

本增量基于 Android 最新第十六增量（1.4.1+23）继续适配 Windows，不另起项目，不移除 Android 端功能。

## 桌面适配

- 使用项目现有的 Flutter Windows Runner 和响应式 `AppShell`：宽屏使用左侧导航栏，窄窗口使用紧凑导航。
- Windows 默认窗口 1440×900，最小窗口 900×600。
- Windows 可使用文件夹选择器、数据备份/恢复、下载目录选择、系统安全存储、分享和外部链接等已有桌面插件。
- Pixiv/Danbooru SQLite 标签词典在 Windows 上使用 `sqflite_common_ffi`，不再因为平台限制而禁用。
- Windows 不调用当前依赖图中未注册的 `app_links` 插件，避免启动时 MissingPluginException。Windows Pixiv OAuth 自定义协议回调需要后续单独实现协议注册/回调接收；Android/macOS 原有回调不变。

## Windows 构建

在安装 Flutter 3.11.4+、Visual Studio 2022（Desktop development with C++）、CMake 和 Windows 10/11 x64 的电脑上，双击 `build_windows.bat`。

脚本会执行 `flutter pub get`、下载并校验 Windows x64 的 `wasm_run` 原生运行时、执行 `flutter build windows --release`，最后生成：

`dist/IllustrationHub-1.4.1+24-Windows-x64.zip`

## 运行时要求

- Windows 10/11 x64。
- Microsoft Edge WebView2 Runtime：用于内嵌浏览器、Cloudflare 验证等功能。大多数 Windows 10/11 设备已预装；若没有，需要安装 Evergreen Runtime。
- 首次使用 Pixiv/Danbooru 大型标签词典时，可在设置中下载词典。

## 验证状态

当前执行环境没有 Flutter/Dart SDK、Windows MSVC 工具链或 Windows 桌面运行环境，因此没有在此处生成或运行 `.exe`。本次完成的是源码适配、Windows 构建脚本和运行包配置；请在 Windows 开发机运行 `build_windows.bat` 生成真正的可执行文件并进行设备验收。
