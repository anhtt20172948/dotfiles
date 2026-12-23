#!/usr/bin/env bash
# install_zsh must not unpack or build a download that does not match its pinned
# SHA-256, after trying every source (DOTF-2 finding). Stand-ins serve the bytes
# and record any unpack; nothing reaches the network.
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd -P)
TMP=$(mktemp -d)
trap 'rm -rf -- "$TMP"' EXIT
mkdir "$TMP/bin" "$TMP/home"

fail() { echo "FAIL: $*" >&2; exit 1; }

# wget -O <output> <url>: record the URL and write bytes that are not the release.
cat >"$TMP/bin/wget" <<'SH'
#!/bin/sh
while [ $# -gt 1 ]; do
	[ "$1" = -O ] && out=$2
	shift
done
printf '%s\n' "$1" >>"$TEST_LOG/urls"
printf 'not the release\n' >"$out"
SH
# GNU timeout is missing on stock macOS.
printf '#!/bin/sh\nshift\nexec "$@"\n' >"$TMP/bin/timeout"
# shellcheck disable=SC2016 # expanded when the stand-in runs
printf '#!/bin/sh\necho unpacked >>"$TEST_LOG/tar"\n' >"$TMP/bin/tar"
chmod +x "$TMP/bin/"*

if HOME="$TMP/home" TEST_LOG="$TMP" PATH="$TMP/bin:$PATH" \
	bash "$ROOT/.local/bin/install_zsh" >"$TMP/out" 2>&1; then
	fail "installed a tampered download: $(cat "$TMP/out")"
fi
grep -q 'SHA-256 mismatch' "$TMP/out" || fail "no mismatch reported: $(cat "$TMP/out")"
[[ $(wc -l <"$TMP/urls") -eq 2 ]] || fail 'did not try the fallback source'
[[ ! -e "$TMP/tar" ]] || fail 'unpacked an unverified download'
[[ ! -e "$TMP/home/.bash_profile" ]] || fail 'changed the shell startup file'
echo "install_zsh_test: ok"
