# IllustrationHub 阅读器滚动稳定性优化

本次基于上一版 `IllustrationHub_reader_scroll_fix` 继续修复，保留现有漫画聚合、书架、下载、翻译和阅读功能，不更换技术栈，也没有整体重做阅读器 UI。

## 本轮修改

1. **当前页只从真实可视区域计算**：为阅读视口设置独立 RenderBox，候选页面必须与屏幕可视矩形相交；不再把 ListView 预加载缓存区里的页面算作当前页。
2. **页码边界增加缓冲**：以屏幕高度约 42% 的位置作为阅读基准线，并加入小幅迟滞区，轻微上下移动时不再频繁来回切换页码。
3. **图片加载时保留临时高度**：垂直阅读模式中，空 URL、缓存检查、网络下载和本地文件加载阶段使用统一的临时占位高度，避免一个很矮的加载圆点突然变成整页图片。
4. **图片尺寸变化时保持阅读位置**：页面尺寸改变后，以当前可见页为锚点补偿 ScrollController 偏移，尽可能让用户眼前的内容留在原位置，而不是被上方图片的高度变化推走。
5. **减弱短促滑动的惯性**：垂直阅读器限制 fling 初始速度并降低惯性比例；手指直接拖动仍保持跟手，不改变横向翻页模式。
6. **进度条跳转改为动态估算**：优先使用已测量页面高度的中位数估算未布局页面，再通过目标页面的实际 RenderBox 对齐，不再把每页都当成固定高度。
7. **收紧自动追加下一话条件**：必须实际处于最后两页附近、滚动方向为向下且剩余距离足够小时才触发；不再只凭一个可能失真的 maxScrollExtent 判断。
8. **保护页码范围和预加载**：PageChanged / SeekToPage 在 Bloc 层限制到有效页码；未解析 URL 不会被错误标记为已预加载，解析完成后可重新预加载。
9. **控制长章节的键对象数量**：离开可视区域较远且已卸载的 GlobalKey 会被回收，页面高度记录仍保留供进度条估算使用。

## 修改文件

- `lib/presentation/reader/widgets/vertical_reader.dart`
- `lib/presentation/reader/widgets/manga_image.dart`
- `lib/presentation/reader/widgets/manga_image_network_view.dart`
- `lib/presentation/reader/widgets/manga_image_file_io.dart`
- `lib/presentation/reader/widgets/manga_image_file.dart`
- `lib/presentation/reader/bloc/reader_bloc.dart`

## 建议验证步骤

在 Windows 开发机解压后进入项目目录执行：

```powershell
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```

安装到 Android 后重点检查：

- 先慢慢向下滑，再用短距离轻扫向上、向下，页码不应突然跳到末页或跳回多页之前。
- 在前面几页停留时，等待尚未解析的图片逐张加载；上方图片变高后，当前屏幕内容应尽量保持在原位置。
- 连续阅读到章节底部，下一话只应在实际接近最后页面时追加，不应在章节前段突然出现底部加载圆点。
- 拖动底部进度条到中间、末尾和重新拖回前面，列表应定位到所选页面，页码与实际可视页面一致。
- 退出后重新进入，检查上次阅读进度恢复。

## 当前验证状态

源码包 ZIP 完整性检查通过；本次修改的 Dart 文件已进行括号/字符串结构静态检查。当前打包环境没有 Flutter / Dart SDK，因此**没有声称 `flutter analyze`、`flutter test` 或 Android APK 编译已经通过**。需要在具备 Flutter SDK 的 Windows 开发机执行上面的命令进行真实构建和设备验证。
