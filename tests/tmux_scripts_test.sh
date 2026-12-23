#!/usr/bin/env bash
# Behaviour of the tmux helper scripts: the sesh picker's kill, the window
# rename prompt, the monitor without a config, idle-agent pruning and ai-lib on
# a bare PATH. Runs on private servers (own TMUX_TMPDIR, temp HOME), so it never
# touches a live tmux.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
SCRIPTS="$ROOT/.config/tmux/scripts"
TMP=$(mktemp -d)
SOCKDIR=$(mktemp -d /tmp/fmscr.XXXXXX)
export HOME="$TMP/home" TMUX_TMPDIR="$SOCKDIR"
export XDG_CONFIG_HOME="$HOME/.config" XDG_CACHE_HOME="$HOME/.cache"
unset TMUX
cleanup() {
  tmux -L main kill-server 2>/dev/null || true
  tmux -L agents kill-server 2>/dev/null || true
  rm -rf -- "$TMP" "$SOCKDIR"
}
trap cleanup EXIT

command -v tmux >/dev/null || {
  echo "skip: tmux not installed"
  exit 0
}
mkdir -p "$HOME/.local/bin" "$XDG_CONFIG_HOME"

fail() {
  echo "FAIL: $*" >&2
  exit 1
}
tm() { tmux -L main -f /dev/null "$@"; }
# wait_for <command...>: poll for up to ten seconds.
wait_for() {
  local i
  for ((i = 0; i < 100; i++)); do
    "$@" && return 0
    sleep 0.1
  done
  return 1
}

# --- sesh picker: Ctrl-d kills only the highlighted session --------------------
# The stand-in fzf runs the real Ctrl-d binding as fzf would, with {2..} quoted,
# on an entry that has no running session of its own.
printf '#!/bin/sh\necho "x dotfiles"\n' >"$HOME/.local/bin/sesh"
printf '#!/bin/sh\nexit 0\n' >"$HOME/.local/bin/fd"
cat >"$HOME/.local/bin/fzf" <<'FZF'
#!/usr/bin/env bash
for arg in "$@"; do
  case $arg in
    'ctrl-d:execute('*)
      command=${arg#ctrl-d:execute(}
      command=${command%%)+*}
      quoted="'dotfiles'"
      sh -c "${command/\{2..\}/$quoted}" 2>/dev/null
      ;;
  esac
done
exit 0
FZF
chmod +x "$HOME/.local/bin/"{sesh,fd,fzf}
tm new-session -d -s dotfiles-old
socket=$(tm display -p '#{socket_path}')
TMUX="$socket,0,0" bash "$SCRIPTS/sesh-picker.sh"
tm has-session -t '=dotfiles-old' 2>/dev/null || fail "Ctrl-d on 'dotfiles' killed 'dotfiles-old'"
tm new-session -d -s dotfiles
TMUX="$socket,0,0" bash "$SCRIPTS/sesh-picker.sh"
if tm has-session -t '=dotfiles' 2>/dev/null; then fail "Ctrl-d did not kill the highlighted session"; fi

# --- rename prompt --------------------------------------------------------------
# On stock macOS `bash` is 3.2, which rejects a fractional read timeout.
window_name() { tm display -p -t "$1" '#{window_name}' 2>/dev/null; }
prompt_shown() { [[ $(tm capture-pane -p -t "$1") == *Rename* ]]; }
is_named() { [[ $(window_name "$1") == "$2" ]]; }
window_gone() { [[ $'\n'$(tm list-windows -a -F '#{window_id}')$'\n' != *$'\n'"$1"$'\n'* ]]; }
open_prompt() {
  local id
  # Not -d: as in the popup, the window being renamed is the current one.
  id=$(tm new-window -P -F '#{window_id}' -n old "bash '$SCRIPTS/rename-window.sh' old; sleep 30")
  wait_for prompt_shown "$id" || fail "rename prompt did not appear"
  printf '%s' "$id"
}
tm set -g remain-on-exit off
tm set -g automatic-rename off
# An arrow key (CSI) and F1 (SS3) must not cancel, nor eat what follows them.
id=$(open_prompt)
tm send-keys -t "$id" Up
tm send-keys -t "$id" F1
tm send-keys -t "$id" -l renamed
tm send-keys -t "$id" Enter
wait_for is_named "$id" renamed || fail "arrow key broke the rename: window is '$(window_name "$id")'"
# A bare Esc cancels: the prompt ends and Enter renames nothing.
id=$(open_prompt)
tm send-keys -t "$id" -l nope
tm send-keys -t "$id" Escape
sleep 1.5
tm send-keys -t "$id" Enter
sleep 0.5
is_named "$id" old || fail "bare Esc did not cancel: window is '$(window_name "$id")'"
tm kill-window -t "$id"
window_gone "$id" || fail "window left behind"

# --- monitor without a config file ----------------------------------------------
out=$(bash "$SCRIPTS/monitor.sh" --status) || fail "monitor.sh exits non-zero without monitor.conf"
[[ $out == *DSK:* ]] || fail "monitor.sh printed no status without monitor.conf: '$out'"
# The CPU sample is cached under the user's cache, never a shared /tmp name.
[[ -d $XDG_CACHE_HOME/tmux-monitor ]] || fail "monitor cache is not under XDG_CACHE_HOME"

# --- pruning idle agents ---------------------------------------------------------
# Two detached sessions last attached long ago; one of them is still printing.
ag() { tmux -L agents -f /dev/null "$@"; }
ag new-session -d -s idle 'sleep 60'
ag new-session -d -s busy 'while :; do date; sleep 1; done'
ag set-option -t idle @ai_popup_last_attached_at 1
ag set-option -t busy @ai_popup_last_attached_at 1
sleep 7
# A clock one day less three seconds ahead puts the cutoff of a one-day TTL
# three seconds ago: after both sessions started, before the latest output.
real_date=$(command -v date)
cat >"$TMP/date" <<DATE
#!/bin/sh
[ "\$1" = +%s ] && { echo \$((\$($real_date +%s) + 86397)); exit; }
exec $real_date "\$@"
DATE
chmod +x "$TMP/date"
# Extracted to a file first: inside "$(...)" bash 3.2 brace-expands the pattern.
sed -n '/^prune_stale_sessions() {$/,/^}$/p' "$SCRIPTS/persistent-ai.sh" >"$TMP/prune.sh"
# shellcheck disable=SC2016 # the inner shell expands these
PATH="$TMP:$PATH" AI_POPUP_TTL_DAYS=1 bash -c '
  source "$1"
  server_name=agents
  prune_stale_sessions' test "$TMP/prune.sh"
if ag has-session -t '=idle' 2>/dev/null; then fail "a silent stale session survived pruning"; fi
ag has-session -t '=busy' 2>/dev/null || fail "pruning killed a detached session that was still printing"

# --- ai-lib on a bare PATH --------------------------------------------------------
# shellcheck disable=SC2016 # the inner shell expands these
out=$(PATH=/nonexistent "$BASH" -c 'source "$1/ai-lib.sh"; printf %s "$PICKER_FZF_COLORS"' test "$SCRIPTS" 2>/dev/null)
[[ $out == *bg:-1* ]] || fail "ai-lib.sh cannot find fzf-colors.sh without dirname on PATH"

echo "tmux_scripts_test: OK"
