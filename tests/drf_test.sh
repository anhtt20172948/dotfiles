#!/usr/bin/env bash
# drf must never reach docker for a path that selects the mounted directory
# itself ("/." or an empty operand) or climbs out of it (a last part of ".."):
# with "/" mounted that is chown/chmod -R on the host root. A name made only of
# newlines is a real leaf and must reach docker with its exact bytes. The parent
# is bound with --mount, which never creates a missing source as -v does, and a
# ':', ',' or '"' in it must not change what gets mounted (DOTF-2 findings).
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
DRF="$ROOT/.local/bin/drf"
tmp=$(mktemp -d)
# Absolute without cd: a failed mktemp must abort here (set -e), never register
# the caller's directory for the recursive cleanup below. The test later cds to /.
case "$tmp" in /*) ;; *) tmp="$PWD/$tmp" ;; esac
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/bin"
# Stand-in for docker: appends each argument NUL-terminated, then a "--call--"
# record, so argument boundaries survive. Log path passed as data; runs nothing.
cat >"$tmp/bin/docker" <<'EOF'
#!/bin/sh
for a in "$@"; do printf '%s\0' "$a" >>"$DRF_TEST_LOG"; done
printf -- '--call--\0' >>"$DRF_TEST_LOG"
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
for path in / /. /.. /tmp/.. /tmp/. /tmp/x/../.. /./; do
	run_bad "chown -R $path" chown -R --owner 0:0 --yes "$path"
	run_bad "chmod -R $path" chmod -R --mode 0777 --yes "$path"
	run_bad "rm -r $path" rm -r --yes "$path"
done
# An empty operand is resolved against the working directory: run it from / so
# the unguarded result would be the mounted host root.
cd /
run_bad "chown -R empty operand" chown -R --owner 0:0 --yes ""
run_bad "chmod -R empty operand" chmod -R --mode 0777 --yes ""
run_bad "rm -r empty operand" rm -r --yes ""
cd "$tmp"
[ ! -e "$DRF_TEST_LOG" ] || { echo "FAIL: docker was invoked:" >&2; cat "$DRF_TEST_LOG" >&2; fail=1; }

# Run drf and require exactly one docker call with this mount and leaf.
# Bash 3.2 (stock macOS): no mapfile, no negative indices.
expect_target() { # mount, leaf, drf arguments
	local mount=$1 leaf=$2; shift 2
	local n=0 calls=0 rec_flag="" rec_mount="" rec_leaf="" last="" r
	: >"$DRF_TEST_LOG"
	"$DRF" "$@" >/dev/null
	# record layout: run --rm --mount SPEC -e DRF_LEAF=LEAF ... --call--
	while IFS= read -r -d '' r; do
		[ "$n" = 2 ] && rec_flag=$r
		[ "$n" = 3 ] && rec_mount=$r
		[ "$n" = 5 ] && rec_leaf=$r
		[ "$r" = "--call--" ] && calls=$((calls + 1))
		last=$r
		n=$((n + 1))
	done <"$DRF_TEST_LOG"
	# --mount reads one CSV record: the source field is quoted, its quotes doubled.
	local want="type=bind,\"src=${mount//\"/\"\"}\",dst=/work"
	if [ "$rec_flag" != --mount ] || [ "$rec_mount" != "$want" ] || [ "$rec_leaf" != "DRF_LEAF=$leaf" ] ||
		[ "$calls" != 1 ] || [ "$last" != "--call--" ]; then
		echo "FAIL: drf $* -> mount '$rec_mount' leaf '$rec_leaf' calls $calls, wanted '$want' 'DRF_LEAF=$leaf' once" >&2
		fail=1
	fi
}
expect_target /tmp drf-test-ok chmod --mode 0755 --yes /tmp/drf-test-ok
expect_target / opt chmod --mode 0755 --yes /opt
expect_target / "$nl" chmod --mode 0755 --yes "/$nl"
expect_target '/srv/a:b,c "d"' f mkfile --yes '/srv/a:b,c "d"/f'
[ "$fail" = 0 ] && echo "drf_test: ok"
exit "$fail"
