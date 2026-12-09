#!/usr/bin/env bash
# 还原 dist/ 中的构建产物（base64 分块 -> 原始文件）
# 用法: bash restore.sh <产物文件名>
#   bash restore.sh ComicReader-1.4.1+23-Android-arm64-v8a.apk
set -e
NAME="$1"
DIR="$(cd "$(dirname "$0")" && pwd)"
if [ ! -d "$DIR/$NAME" ]; then
  echo "未找到分块目录: $DIR/$NAME" >&2
  exit 1
fi
cat "$DIR/$NAME"/part* | base64 -d > "$DIR/$NAME"
echo "已还原: $DIR/$NAME"
echo "实际 sha256:"
sha256sum "$DIR/$NAME"
echo "期望 sha256:"
cat "$DIR/$NAME.sha256"
