#!/usr/bin/env bash
# 用法: bash restore.sh <文件名>
# 例:   bash restore.sh ComicReader-1.4.0-Android-arm64-v8a.apk
set -e
NAME="$1"
DIR="$(cd "$(dirname "$0")" && pwd)"
cat "$DIR/$NAME"/part* | base64 -d > "$DIR/$NAME"
echo "已还原: $DIR/$NAME"
echo "校验和:"
sha256sum "$DIR/$NAME"
echo "期望值(见 $NAME.sha256):"
cat "$DIR/$NAME.sha256"
