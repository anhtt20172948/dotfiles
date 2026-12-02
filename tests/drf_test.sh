#!/usr/bin/env bash
# drf must never reach docker for a path whose last part is "." or "..":
# the parent would be "/" (or above the named dir) and chown/chmod -R would hit the host root.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
DRF="$ROOT/.local/bin/drf"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/bin"
# Stand-in for docker: records the call instead of running anything.
cat >"$tmp/bin/docker" <<EOF
#!/bin/sh
echo "\$@" >>"$tmp/docker.calls"
EOF
chmod +x "$tmp/bin/docker"
export PATH="$tmp/bin:$PATH"

fail=0
for path in / /. /.. /tmp/.. /tmp/. /tmp/x/../.. /./; do
	for op in "chown -R 0:0" "chmod -R 0777" "rm -r"; do
		# shellcheck disable=SC2086
		if "$DRF" $op --yes "$path" >/dev/null 2>&1; then
			echo "FAIL: drf $op $path succeeded" >&2; fail=1
		fi
	done
done
[ ! -e "$tmp/docker.calls" ] || { echo "FAIL: docker was invoked:" >&2; cat "$tmp/docker.calls" >&2; fail=1; }

# A normal path still reaches docker.
"$DRF" chmod --mode 0755 --yes /tmp/drf-test-ok >/dev/null
[ -s "$tmp/docker.calls" ] || { echo "FAIL: valid path did not reach docker" >&2; fail=1; }
[ "$fail" = 0 ] && echo "drf_test: ok"
exit "$fail"
