#!/bin/bash
# 发布收尾：从指定分支导出四平台 + Android APK → 打包 → 更新 itchio 文件夹 → 更新 release web.tar.gz。
# 用 worktree 在目标分支导出，不污染当前工作区。
# 用法：bash scripts/publish.sh [branch]   （默认 main = 基础版）
# 注意：devlog / Notion 是内容型，仍手动；本脚本只做机械部分。
set -euo pipefail

BRANCH="${1:-main}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WT="/tmp/mm-publish-$BRANCH"
DESKTOP="$HOME/Desktop/itchio-上传"
TAG="v1.0.0"   # 基础版 release tag（完整版走其它 tag 时改这里）

echo "==> 从 $BRANCH 分支导出（worktree）"
rm -rf "$WT"
git -C "$ROOT" worktree add "$WT" "$BRANCH" 2>&1 | tail -1
cd "$WT"
mkdir -p build/web build/macos build/windows build/linux build/android

echo "==> 导入资源"
godot --headless --path . --import >/dev/null 2>&1 || true

echo "==> 导出四平台"
godot --headless --path . --export-release "Web"              build/web/index.html
godot --headless --path . --export-release "macOS"            build/macos/MagicMachines.zip
godot --headless --path . --export-release "Windows Desktop"  build/windows/MagicMachines.exe
godot --headless --path . --export-release "Linux"            build/linux/MagicMachines.x86_64

echo "==> 导出 Android APK（debug 签名；release keystore 待建）"
if grep -q '^name="Android"' export_presets.cfg 2>/dev/null; then
  ADB="$HOME/Library/Android/sdk/platform-tools/adb"
  [ -x "$ADB" ] && "$ADB" start-server >/dev/null 2>&1 || true
  godot --headless --path . --export-debug "Android" build/android/MagicMachines-debug.apk
else
  echo "  (该分支无 Android 导出预设，跳过 APK)"
fi

echo "==> 打包"
OUT=/tmp/mm-publish-out
rm -rf "$OUT"; mkdir -p "$OUT"
cp build/macos/MagicMachines.zip "$OUT/MagicMachines_macOS.zip"
(cd build/windows && zip -q -r "$OUT/MagicMachines_Windows.zip" MagicMachines.exe MagicMachines.pck)
(cd build/linux   && zip -q -r "$OUT/MagicMachines_Linux.zip"   MagicMachines.x86_64 MagicMachines.pck)
(cd build/web     && zip -q -r "$OUT/MagicMachines_网页版_HTML5.zip" . -x '*.import')
tar czf "$OUT/web.tar.gz" -C build/web --exclude='*.import' .
[ -f build/android/MagicMachines-debug.apk ] && cp build/android/MagicMachines-debug.apk "$OUT/MagicMachines_Android_debug.apk"

echo "==> 更新 itchio 文件夹"
mkdir -p "$DESKTOP"
cp "$OUT"/MagicMachines_*.zip "$OUT"/web.tar.gz "$DESKTOP"/
[ -f "$OUT/MagicMachines_Android_debug.apk" ] && cp "$OUT/MagicMachines_Android_debug.apk" "$DESKTOP"/

echo "==> 更新 release $TAG"
if command -v gh >/dev/null 2>&1; then
  gh release upload "$TAG" "$OUT/web.tar.gz" --clobber
else
  echo "  (gh 不可用，跳过 release 更新)"
fi

echo "==> 清理 worktree"
cd "$ROOT" && git worktree remove "$WT" --force

echo "==> 完成。交付物："
ls -la "$DESKTOP"/MagicMachines_*.zip "$DESKTOP"/web.tar.gz "$DESKTOP"/MagicMachines_*.apk 2>/dev/null | awk '{print $5, $9}'
