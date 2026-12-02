#!/usr/bin/env bash
# drf must never reach docker for a path that selects the mounted directory
# itself ("/.", an empty operand, a newline-only name under "/") or climbs out of
# it (a last part of ".."): with "/" mounted that is chown/chmod -R on the host root.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
DRF="$ROOT/.local/bin/drf"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/bin"
# Stand-in for docker: records its arguments (log path passed as data), runs nothing.
cat >"$tmp/bin/docker" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >>"$DRF_TEST_LOG"
EOF
chmod +x "$tmp/bin/docker"
export DRF_TEST_LOG="$tmp/docker.calls"
# The path may contain ':' or spaces, so prepend it and then prove the stand-in is what resolves.
export PATH="$tmp/bin:$PATH"
[ "$(command -v docker)" = "$tmp/bin/docker" ] || { echo "FAIL: stand-in docker not first on PATH; refusing to run" >&2; exit 1; }

fail=0
nl=$'\n'
run_bad() { # description, then drf arguments
	local desc=$1; shift
	if "$DRF" "$@" >/dev/null 2>&1; then echo "FAIL: drf $desc succeeded" >&2; fail=1; fi
}
for path in / /. /.. /tmp/.. /tmp/. /tmp/x/../.. /./ ""; do
	run_bad "chown -R $path" chown -R --owner 0:0 --yes "$path"
	run_bad "chmod -R $path" chmod -R --mode 0777 --yes "$path"
	run_bad "rm -r $path" rm -r --yes "$path"
done
[ ! -e "$DRF_TEST_LOG" ] || { echo "FAIL: docker was invoked:" >&2; cat "$DRF_TEST_LOG" >&2; fail=1; }

# A normal path reaches docker with its parent mounted and its leaf passed.
"$DRF" chmod --mode 0755 --yes /tmp/drf-test-ok >/dev/null
grep -q -- '-v /tmp:/work -e DRF_LEAF=drf-test-ok ' "$DRF_TEST_LOG" || { echo "FAIL: valid path did not reach docker with the right target" >&2; fail=1; }
# A name directly under / mounts / but targets a real leaf.
: >"$DRF_TEST_LOG"
"$DRF" chmod --mode 0755 --yes /opt >/dev/null
grep -q -- '-v /:/work -e DRF_LEAF=opt ' "$DRF_TEST_LOG" || { echo "FAIL: /opt did not map to parent / leaf opt" >&2; fail=1; }
# A name made only of newlines is a real leaf: its exact bytes must reach docker,
# never an empty leaf (which would select the mounted / itself).
: >"$DRF_TEST_LOG"
"$DRF" chmod --mode 0755 --yes "/$nl" >/dev/null
grep -q -- "^ -e DRF_OWNER= -e DRF_MODE=0755" "$DRF_TEST_LOG" || { echo "FAIL: newline-only leaf lost its bytes" >&2; fail=1; }
[ "$fail" = 0 ] && echo "drf_test: ok"
exit "$fail"
