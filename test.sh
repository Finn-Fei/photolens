#!/usr/bin/env bash
# 单元测试：编译 PhotoLens/Core.swift + PhotoLens/Tests/main.swift 并运行。
# 用法：./test.sh   （全部通过返回 0，有失败返回 1）
set -uo pipefail
cd "$(dirname "$0")"

out=$(mktemp -t photolens-tests)
trap 'rm -f "$out"' EXIT

if ! xcrun swiftc -swift-version 5 -target arm64-apple-macos13.0 \
  -o "$out" PhotoLens/Core.swift PhotoLens/Tests/main.swift \
  -framework Cocoa -framework ImageIO -framework CoreImage; then
  echo "FAIL 编译失败"
  exit 1
fi

"$out"
