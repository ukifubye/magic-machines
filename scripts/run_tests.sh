#!/usr/bin/env bash
# 跑全套测试 + 全部脚本的类型检查。任何 SCRIPT ERROR / Parse Error / Failed to load 都算失败，
# 不能只看「通过」字样：运行时错误只会终止出错的函数，退出码仍是 0，断言会被悄悄跳过。
# 用法：bash scripts/run_tests.sh        （在项目根目录或任意位置）
set -u
cd "$(dirname "$0")/.."

# macOS 没有 timeout；godot 出致命错误会弹模态框无限挂起，用 perl alarm 兜底。
run() { perl -e 'alarm shift; exec @ARGV' "$@"; }

fail=0
bad_pattern='SCRIPT ERROR|Parse Error|Failed to load script|AI 动作被拒'
# 汇总行两种写法都要接住：「失败 3」「失败：3」和「2 通过 / 8 失败」「通过 2 / 失败 8」
fail_summary_pattern='失败[:：]?[[:space:]]*[1-9]|[1-9][0-9]*[[:space:]]*失败'

for f in tests/test_*.gd; do
  t=$(basename "$f" .gd)
  out=$(run 300 godot --headless --path . --script "res://tests/$t.gd" 2>&1)
  summary=$(printf '%s\n' "$out" | grep -E "通过|失败" | tail -1)
  errs=$(printf '%s\n' "$out" | grep -E "$bad_pattern" | head -3)
  printf "%-22s %s\n" "$t" "${summary:-（没有汇总行）}"
  if [ -z "$summary" ] || printf '%s' "$summary" | grep -qE "$fail_summary_pattern" || [ -n "$errs" ]; then
    fail=1
    [ -n "$errs" ] && printf '    %s\n' "$errs"
  fi
done

echo "--- 类型检查（--check-only）"
for f in $(find src scenes -name '*.gd'); do
  out=$(run 60 godot --headless --path . --check-only --script "res://$f" 2>&1 | grep -E "ERROR|WARNING")
  if [ -n "$out" ]; then
    fail=1
    echo "== $f"; echo "$out"
  fi
done

echo "---"
if [ "$fail" -eq 0 ]; then
  echo "全部通过"
else
  echo "有失败项，见上"
fi
exit "$fail"
