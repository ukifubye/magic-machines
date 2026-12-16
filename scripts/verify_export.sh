#!/bin/bash
# 导出 Web 版并体检：把 .pck 复制到一个没有项目文件的临时目录，只用 .pck 跑探针。
#   bash scripts/verify_export.sh
set -e
cd "$(dirname "$0")/.."
perl -e 'alarm shift; exec @ARGV' 600 godot --headless --path . --export-release "Web" build/web/index.html >/tmp/mm_export.log 2>&1 || { echo "导出失败，见 /tmp/mm_export.log"; exit 1; }
tmp=$(mktemp -d)
cp build/web/index.pck "$tmp/game.pck"
cp scripts/export_probe.gd "$tmp/probe.gd"
out=$(cd "$tmp" && perl -e 'alarm shift; exec @ARGV' 120 godot --headless --main-pack "$tmp/game.pck" --script "$tmp/probe.gd" 2>&1 || true)
echo "$out" | grep -E "EXPORT_PROBE|ERROR: Can't open" || true
rm -rf "$tmp"
echo "$out" | grep -q "EXPORT_PROBE_OK" && echo "导出体检通过" || { echo "导出体检失败"; exit 1; }
