#!/bin/sh
# TLC で Spec/ のモデルを検査する。作業ファイルは /tmp に置く。
set -eu

root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
jar=${TLA2TOOLS_JAR:-"$root/.build/tla2tools.jar"}
url="https://github.com/tlaplus/tlaplus/releases/download/v1.7.4/tla2tools.jar"

if [ ! -f "$jar" ]; then
  mkdir -p "$(dirname "$jar")"
  curl -fsSL -o "$jar" -L "$url"
fi

python3 "$root/scripts/check_spec_manifest.py"

cd "$root/Spec"
# 四つのモデルは独立している。直列にすると待ち時間だけが増える。
# 標準モジュールは java.io.tmpdir へ同時に書き出される。同じ /tmp を共有すると
# 解析中に NullPointerException になり、モデル検査が落ちる。
pids=""
for spec in Store:TaskAdmission Slot:TaskAdmission Runner:TaskAdmission SelfWait:SelfWait; do
  config=${spec%%:*}
  module=${spec#*:}
  work="/tmp/tlc-$config"
  rm -rf "$work"
  mkdir -p "$work"
  java -Djava.io.tmpdir="$work" -XX:+UseParallelGC -jar "$jar" \
    -workers 1 \
    -metadir "$work/meta" \
    -config "$config.cfg" \
    "$module.tla" > "$work/log" 2>&1 &
  pids="$pids $config:$!"
done

status=0
for item in $pids; do
  config=${item%%:*}
  pid=${item#*:}
  echo "== TLC $config =="
  if ! wait "$pid"; then
    status=1
  fi
  cat "/tmp/tlc-$config/log"
done
exit "$status"
