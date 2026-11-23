#!/usr/bin/env bash
# 版本防漂移校验：Info.plist / CHANGELOG 首条 / README / 最新 tag 必须一致。
# 用法：./check-release.sh   （一致返回 0，不一致返回 1）
set -uo pipefail
cd "$(dirname "$0")"

fail=0
report() { printf '%-28s %s\n' "$1" "$2"; }
bad() { printf '%-28s %s  ← 不一致\n' "$1" "$2"; fail=1; }

# 1. Info.plist 里的 Bundle 版本
plist=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" PhotoLens/Info.plist 2>/dev/null | tr -d '[:space:]')
report "Info.plist" "${plist:-<读取失败>}"
[ -n "$plist" ] || fail=1

# 2. CHANGELOG 首条版本（第一个 `## PhotoLens-x.y.z` 标题）
changelog=$(grep -m1 -E '^## PhotoLens-[0-9]' CHANGELOG.md | sed -E 's/^## PhotoLens-([0-9.]+).*/\1/')
report "CHANGELOG 首条" "${changelog:-<未找到>}"

# 3. README 里出现的每个版本串（badge 的双横线先归一化）
readme_versions=$(sed 's/PhotoLens--/PhotoLens-/g' README.md \
  | grep -oE 'PhotoLens-[0-9]+\.[0-9]+(\.[0-9]+)?' | sed 's/PhotoLens-//' | sort -u)
if [ -z "$readme_versions" ]; then
  report "README" "<未找到版本串>"; fail=1
else
  while IFS= read -r v; do
    report "README" "$v"
    [ "$v" = "$plist" ] || bad "README" "$v"
  done <<< "$readme_versions"
fi

# 4. 最新 tag
latest_tag=$(git tag -l 'PhotoLens-*' | grep -E '^PhotoLens-[0-9]+\.[0-9]+(\.[0-9]+)?$' | sort -V | tail -1)
report "最新 tag" "${latest_tag:-<无>}"
[ "$latest_tag" = "PhotoLens-$plist" ] || bad "最新 tag" "$latest_tag"

# 5. 交叉比对前三处
[ "$changelog" = "$plist" ] || bad "CHANGELOG 首条" "$changelog"
if [ "$(printf '%s\n' "$readme_versions" | grep -c .)" != "1" ]; then
  echo "README                       出现多个版本  ← 不一致"; fail=1
fi

echo
if [ "$fail" -eq 0 ]; then
  echo "OK 版本一致：$plist"
else
  echo "FAIL 版本不一致（以 Info.plist 为准）"
fi
exit "$fail"
