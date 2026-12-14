#!/usr/bin/env python3
"""Spec/required.txt の不変条件と活性が、TLA+ と TLC の設定に残っていることを確認する。"""

from __future__ import annotations

import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SPEC = ROOT / "Spec"
REQUIRED = SPEC / "required.txt"


def parse_required(text: str) -> list[dict[str, object]]:
    blocks: list[dict[str, object]] = []
    current: dict[str, object] | None = None
    for raw in text.splitlines():
        line = raw.split("#", 1)[0].strip()
        if not line:
            continue
        if line.startswith("[") and line.endswith("]"):
            current = {"module": line[1:-1], "configs": [], "entries": []}
            blocks.append(current)
            continue
        if current is None:
            raise SystemExit(f"セクションの外に行があります: {line}")
        if line.startswith("configs"):
            _, value = line.split("=", 1)
            current["configs"] = value.split()
            continue
        kind, name = line.split(None, 1)
        if kind not in {"INVARIANT", "PROPERTY"}:
            raise SystemExit(f"未知の項目です: {line}")
        entries = current["entries"]
        assert isinstance(entries, list)
        entries.append((kind, name))
    if not blocks:
        raise SystemExit("required.txt にセクションがありません。")
    return blocks


def main() -> int:
    blocks = parse_required(REQUIRED.read_text(encoding="utf-8"))
    failures: list[str] = []
    for block in blocks:
        module = str(block["module"])
        source = (SPEC / module).read_text(encoding="utf-8")
        configs = block["configs"]
        assert isinstance(configs, list)
        entries = block["entries"]
        assert isinstance(entries, list)
        for kind, name in entries:
            if not isinstance(kind, str) or not isinstance(name, str):
                raise SystemExit("項目の形式が不正です。")
            if f"{name} ==" not in source and f"{name}==" not in source:
                failures.append(f"{module} に {name} の定義がありません。")
        for config_name in configs:
            if not isinstance(config_name, str):
                raise SystemExit("設定ファイル名が不正です。")
            config = (SPEC / config_name).read_text(encoding="utf-8")
            for kind, name in entries:
                if not isinstance(kind, str) or not isinstance(name, str):
                    continue
                if f"{kind} {name}" not in config:
                    failures.append(f"{config_name} に {kind} {name} がありません。")
    if failures:
        print("\n".join(failures), file=sys.stderr)
        return 1
    print(f"required specs: {sum(len(block['entries']) for block in blocks)} entries")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
