#!/usr/bin/env bash
# 还原仓库中的二进制资源（base64 分块 -> 原始文件）
#
# 目录约定：assets/b64/<a__b__c.png>/partNNN
#           目录名中的 "__" 表示原路径分隔符 "/"，还原时必须转回，
#           否则资源会被平铺到仓库根目录，导致构建时找不到
#           assets/fonts/NotoSansSC.ttf、android/app/src/main/res/... 等文件。
#
# 用法: bash tools/restore_assets.sh
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

if [ ! -d assets/b64 ]; then
  echo "未找到 assets/b64，跳过二进制资源还原。"
  exit 0
fi

count=0
find assets/b64 -mindepth 1 -type d | while read -r d; do
  base="$(basename "$d")"
  # 目录名 -> 原始相对路径（__ -> /）
  rel="${base//__//}"
  target="$ROOT/$rel"
  mkdir -p "$(dirname "$target")"
  cat "$d"/part* \
    | sed -e 's/A~K/AK/g' -e 's/A!I/AI/g' -e 's/g~h/gh/g' -e 's/s~k/sk/g' \
          -e 's/x~x/xox/g' -e 's/e~J/eyJ/g' -e 's/~BEGIN/-----BEGIN/g' \
    | base64 -d > "$target"
  echo "已还原: $rel"
done
echo "二进制资源还原完成。"
