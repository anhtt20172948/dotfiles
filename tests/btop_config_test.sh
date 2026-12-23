#!/usr/bin/env bash
# Running btop must not dirty the dotfiles checkout (DOTF-2): the installed
# config is a link into it, and btop can write its settings back on exit.
# Starts btop in a scratch HOME on a copy of the file, changes a setting on
# screen, quits, and requires the copy to be untouched.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
CONF=$ROOT/.config/btop/btop.conf

fail() {
	echo "FAIL: $*" >&2
	exit 1
}

# Older btop wrote True/False; current btop writes true/false.
if grep -nE '^[a-z_0-9]+ = (True|False)$' "$CONF"; then
	fail "btop.conf has capitalised booleans (old btop format)"
fi

for tool in btop tmux; do
	command -v "$tool" >/dev/null || {
		echo "skip: $tool not installed"
		exit 0
	}
done

TMP=$(mktemp -d)
SOCK="btop-conf-$$"
trap 'tmux -L "$SOCK" kill-server 2>/dev/null || true; rm -rf -- "$TMP"' EXIT
mkdir -p "$TMP/home/.config/btop"
cp "$CONF" "$TMP/home/.config/btop/btop.conf"

tmux -L "$SOCK" -f /dev/null new-session -d -s t -x 160 -y 50 \
	"env HOME='$TMP/home' XDG_CONFIG_HOME='$TMP/home/.config' TERM=xterm-256color btop"

# Wait for the first frame, then quit and wait for btop to exit (which ends the session).
for _ in $(seq 100); do
	grep -q 'cpu' <<<"$(tmux -L "$SOCK" capture-pane -p -t t 2>/dev/null)" && break
	sleep 0.1
done
# 1 hides the cpu box, which btop keeps in shown_boxes.
tmux -L "$SOCK" send-keys -t t 1
sleep 0.5
tmux -L "$SOCK" send-keys -t t q
for _ in $(seq 100); do
	tmux -L "$SOCK" has-session -t t 2>/dev/null || break
	sleep 0.1
done
tmux -L "$SOCK" has-session -t t 2>/dev/null && fail "btop did not exit after q"

if ! cmp -s "$CONF" "$TMP/home/.config/btop/btop.conf"; then
	diff -u "$CONF" "$TMP/home/.config/btop/btop.conf" >&2 || true
	fail "btop $(btop --version | sed -n '1s/\x1b\[[0-9;]*m//g; 1s/.*: *//p') wrote its settings into the tracked btop.conf"
fi
echo "OK: btop leaves the tracked btop.conf unchanged"
