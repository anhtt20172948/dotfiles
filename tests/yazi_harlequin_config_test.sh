#!/usr/bin/env bash
# SQLite opens in lazysql; Harlequin stays bound and previews remain on duckdb.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd -P)

python3 - "$ROOT" <<'PY'
import sys
import tomllib
from pathlib import Path

cfg = Path(sys.argv[1]) / ".config/yazi"
with (cfg / "yazi.toml").open("rb") as source:
    config = tomllib.load(source)
with (cfg / "keymap.toml").open("rb") as source:
    keymap = tomllib.load(source)

def require(condition, message):
    if not condition:
        sys.exit(f"FAIL: {message}")

require(
    config["opener"].get("database") == [{"run": "harlequin %s", "block": True}],
    "database opener must pass file paths to fullscreen Harlequin",
)
require(
    config["opener"].get("browse") == [{"run": "lazysql %s", "block": True}],
    "browse opener must pass selected file paths to fullscreen lazysql",
)
require(
    config.get("open", {}).get("prepend_rules")
    == [{"url": "*.{db,sqlite,sqlite3}", "use": "browse"}],
    "only db/sqlite/sqlite3 should open in lazysql ahead of default rules",
)
bindings = [entry for entry in keymap["mgr"]["prepend_keymap"] if entry["on"] == ["g", "h"]]
require(
    bindings == [{"on": ["g", "h"], "run": "shell --block -- harlequin %h",
                  "desc": "Open with harlequin"}],
    "g h must open the hovered file in fullscreen Harlequin",
)
require(
    {"url": "*.{csv,tsv,parquet,xlsx,db,duckdb}", "run": "duckdb-guard"}
    in config["plugin"]["prepend_previewers"],
    "duckdb preview routing must remain unchanged",
)
print("yazi harlequin config OK")
PY
