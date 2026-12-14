#!/bin/sh
# ファイル直下の関数宣言を SwiftLint で検査する。バイナリは .build に置く。
set -eu

root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
version=0.65.1
binary="$root/.build/swiftlint"
url="https://github.com/realm/SwiftLint/releases/download/${version}/swiftlint_linux_amd64.zip"

if [ ! -x "$binary" ]; then
  mkdir -p "$root/.build"
  archive=$(mktemp)
  curl -fsSL -o "$archive" -L "$url"
  # 動的リンク版は Ubuntu のランナーに libxml2 がなく起動できない。
  unzip -p "$archive" swiftlint-static > "$binary"
  chmod +x "$binary"
  rm -f "$archive"
fi

cd "$root"
"$binary" lint --strict
