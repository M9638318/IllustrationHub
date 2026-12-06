# dist/ — 预编译产物（base64 分块存储）

GitHub 文件 API 仅支持文本内容，因此二进制安装包以 base64 分块存储，**无损可还原**。

## 还原方法

```bash
cd dist
bash restore.sh ComicReader-1.4.0-Android-arm64-v8a.apk
```

或手动:

```bash
cat <文件名>/part* | base64 -d > <文件名>
sha256sum <文件名>   # 与 <文件名>.sha256 比对
```

## 产物列表

| 文件 | 平台 |
|------|------|
| ComicReader-1.4.0-Android-arm64-v8a.apk | Android 64位（绝大多数现代手机） |
| ComicReader-1.4.0-Android-armeabi-v7a.apk | Android 32位（老款手机） |
| ComicReader-1.4.0-Linux-x64.tar.gz | Linux 桌面版 x64（解压后运行 bundle/comic_reader） |
| ComicReader-1.4.0-Web.zip | Web 版（解压后任意静态服务器托管） |

版本 1.4.0 (build 2013)。各文件的 SHA256 见同名 `.sha256` 文件。
