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
for spec in Store:TaskAdmission Slot:TaskAdmission Runner:TaskAdmission SelfWait:SelfWait; do
  config=${spec%%:*}
  module=${spec#*:}
  echo "== TLC $config ($module) =="
  java -XX:+UseParallelGC -jar "$jar" \
    -workers 2 \
    -metadir "/tmp/tlc-$config" \
    -config "$config.cfg" \
    "$module.tla"
done
