#!/usr/bin/env bash
# Yazi 26 substitutes file placeholders before launching the opener shell.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd -P)

python3 - "$ROOT" <<'PY'
import sys
import tomllib
from pathlib import Path

with (Path(sys.argv[1]) / ".config/yazi/yazi.toml").open("rb") as source:
    config = tomllib.load(source)

openers = {
    "edit": [{"run": "nvim %s", "block": True}],
    # macOS usually has no vlc on PATH, so it opens media with `open`.
    "play": [
        {"run": "vlc %s", "block": False, "for": "linux"},
        {"run": "open %s", "block": False, "for": "macos"},
    ],
}
for name, want in openers.items():
    if config["opener"].get(name) != want:
        sys.exit(f"FAIL: {name} opener is {config['opener'].get(name)}, want {want}")

print("yazi openers config OK")
PY
