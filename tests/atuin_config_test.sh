#!/usr/bin/env bash
# Atuin must not record a password given inline on a command line, and must
# still record the harmless commands that look close (DOTF-2). Records each
# command into a scratch history with the tracked config: atuin prints an id
# only for a command it keeps.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)

command -v atuin >/dev/null || {
	echo "skip: atuin not installed"
	exit 0
}

TMP=$(mktemp -d)
trap 'rm -rf -- "$TMP"' EXIT
mkdir -p "$TMP/config"
cp "$ROOT/.config/atuin/config.toml" "$TMP/config/"

# Recorded from /, because cwd_filter drops everything run under /tmp.
record() {
	(cd / && HOME="$TMP" XDG_CONFIG_HOME="$TMP/config" XDG_DATA_HOME="$TMP/data" \
		ATUIN_CONFIG_DIR="$TMP/config" ATUIN_SESSION=00000000000000000000000000000000 \
		atuin history start -- "$1")
}

failed=0
# Expanded at run time so that the secret scan does not read these as real.
pw=hunter2
while IFS= read -r line; do
	[[ -z $(record "$line") ]] || {
		echo "FAIL: recorded: $line" >&2
		failed=1
	}
done <<SECRETS
mysql -u root -p$pw shop
mysqldump -h db.example.com -p'$pw' shop
curl -u alice:$pw https://example.com
curl -sSu 'alice:$pw' https://example.com
curl --user=alice:$pw https://example.com
PGPASSWORD=$pw psql -h db.example.com shop
export MYSQL_PWD=$pw
SECRETS
while IFS= read -r line; do
	[[ -n $(record "$line") ]] || {
		echo "FAIL: dropped: $line" >&2
		failed=1
	}
done <<'HARMLESS'
mysql -u root -p shop
mysql -P 3306 -h db.example.com
curl -u alice https://example.com
curl --url https://example.com:8080/health
mkdir -p build
HARMLESS
[[ $failed == 0 ]] || exit 1
echo "OK: atuin drops inline passwords and keeps the rest"
