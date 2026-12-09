# IllustrationHub Phase 2 — Eleventh Increment

## 修复：详情页点击单个标签搜索为 0 条

根因：详情页单标签点击也会设置 `SearchFilters.requiredTagsText`。部分来源的搜索 API 返回的摘要数据不包含完整标签，导致合法搜索结果在本地二次过滤时全部被排除。

### 行为调整

- 单标签点击：仍然向所有启用来源提交统一中文标签；不额外执行本地标签 AND 过滤，避免搜索摘要缺少标签时误报 0 条。
- 长按多选：继续执行本地严格 AND 过滤，必须同时包含全部选中标签。
- 手动搜索及来源原有搜索适配器未改变。

### 新增回归测试

`test/presentation/search/bloc/search_cubit_test.dart`：模拟某来源按中文标签返回作品，但搜索摘要 `tags` 为空；验证单标签搜索仍展示该作品。

### 版本

`1.4.1+18`

### 验证边界

原始 ZIP 通过 `unzip -t`。当前环境没有 Flutter / Dart SDK，测试、静态分析和 APK 构建尚未执行。
