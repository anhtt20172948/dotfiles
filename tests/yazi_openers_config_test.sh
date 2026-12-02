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

for name, command, block in [("edit", "nvim %s", True), ("play", "vlc %s", False)]:
    if config["opener"].get(name) != [{"run": command, "block": block}]:
        sys.exit(f"FAIL: {name} must pass selected paths using %s and preserve block={block}")

print("yazi openers config OK")
PY
