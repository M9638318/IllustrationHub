#!/usr/bin/env bash
# 还原仓库中的二进制资源（base64 分块 -> 原始文件）
# 用法: bash tools/restore_assets.sh
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
find assets/b64 -mindepth 1 -type d | while read -r d; do
  base="$(basename "$d")"
  target="$ROOT/$base"
  mkdir -p "$(dirname "$target")"
  cat "$d"/part* | base64 -d > "$target"
  echo "已还原: $base"
done
echo "完成。"
