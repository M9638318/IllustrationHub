# IllustrationHub 标签词典来源与许可

本项目的大型离线标签词典由用户在 Android / iOS / macOS 设置页主动下载，或从本地导入；本源码压缩包不内置第三方 SQLite 数据库文件。下载后的数据库仅保存在应用本地目录，按需查询，不会将数十万条记录一次性载入内存。

## Pixiv 标签中英文对照表

- 上游项目：<https://github.com/ffdkj/Pixiv_Tag-Chinese-English-Translation-Table>
- 数据文件：`tag.sqlite`
- README 公示字段：`name`、`cn_name`、`en_name`、`posts`、`categories`
- 项目 README 在 2026-12-04 公示收录约 169,445+ 条标签。
- 许可：MIT License
- 版权所有声明：Copyright (c) 2026 ffdkj <2624696826@qq.com>

## Danbooru 标签中英文对照表

- 上游项目：<https://github.com/ffdkj/ffdkj-Danbooru_Tag-Chinese-English-Translation-Table>
- 数据文件：`tag.sqlite`
- README 公示字段：`name`、`category`、`cn_name`、`post_count`
- 项目 README 在 2026-12-04 公示收录约 340,617+ 条标签。
- 许可：MIT License
- 版权所有声明：Copyright (c) 2026 ffdkj <2624696826@qq.com>

两个仓库的 LICENSE 文件均声明 MIT License。再分发数据库文件或其 substantial portions 时，应一并保留相应版权声明与 MIT 许可文本。本项目当前采用用户端按需下载 / 手动导入方式，避免在本项目发行包内复制大体积第三方数据库。

## 归一化优先级

1. 用户自定义映射（最高优先级）
2. 已下载的 Pixiv / Danbooru SQLite 词典
3. IllustrationHub 内置基础别名
4. 未知标签保留归一化后的原文，不猜测翻译

Pixiv 数据库的 `name` 与 `en_name` 都会映射到 `cn_name`；Danbooru 数据库的 `name` 映射到 `cn_name`。数据库查询按当前搜索结果页中的标签按需进行，并使用有上限的内存缓存。
