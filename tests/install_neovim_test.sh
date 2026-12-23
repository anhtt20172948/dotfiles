#!/usr/bin/env bash
# install_neovim must survive a re-run after upstream moved the nightly tag, build
# the fetched master rather than the stale local branch, and never leave an empty
# (current directory) entry in LD_LIBRARY_PATH. Source: DOTF-2 findings. Uses a
# local git remote, a temp $HOME and stand-ins for make and nvim; no network.
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd -P)
# install_neovim is a Linux builder that needs Bash 4 (mapfile) and nproc.
command -v nproc >/dev/null 2>&1 || { echo "skip: install_neovim needs nproc"; exit 0; }
TMP=$(mktemp -d)
trap 'rm -rf -- "$TMP"' EXIT
export HOME="$TMP/home"
export GIT_CONFIG_GLOBAL="$TMP/gitconfig" GIT_CONFIG_SYSTEM=/dev/null
unset LD_LIBRARY_PATH
git config --global user.name test
git config --global user.email test@example.com
git config --global init.defaultBranch master

fail() { echo "FAIL: $*" >&2; exit 1; }

REMOTE="$TMP/remote"
git init -q "$REMOTE"
git -C "$REMOTE" commit -q --allow-empty -m one
git -C "$REMOTE" tag nightly

mkdir -p "$HOME/.local/bin" "$HOME/src" "$TMP/bin"
git clone -q "$REMOTE" "$HOME/src/neovim"
printf '#!/bin/sh\nexit 0\n' >"$TMP/bin/make"
printf '#!/bin/sh\necho "NVIM v0.0.0"\n' >"$HOME/.local/bin/nvim"
chmod +x "$TMP/bin/make" "$HOME/.local/bin/nvim"
export PATH="$TMP/bin:$PATH"

# Upstream moves on: master advances and the nightly tag is re-pointed.
git -C "$REMOTE" commit -q --allow-empty -m two
git -C "$REMOTE" tag -f nightly >/dev/null
NEW=$(git -C "$REMOTE" rev-parse HEAD)

for version in master nightly; do
	git -C "$HOME/src/neovim" checkout -q master
	printf 'y\n' | bash "$ROOT/.local/bin/install_neovim" "$version" >"$TMP/out" 2>&1 ||
		fail "$version: $(cat "$TMP/out")"
	[[ $(git -C "$HOME/src/neovim" rev-parse HEAD) == "$NEW" ]] || fail "$version: built a stale commit"
done

# The lines added to ~/.zshrc, evaluated by a shell that had no LD_LIBRARY_PATH
# and by one that had.
# shellcheck disable=SC2016 # expanded by the child shell
show='. "$HOME/.zshrc"; printf %s "$LD_LIBRARY_PATH"'
[[ $(bash -c "$show") == "$HOME/.local/lib" ]] || fail "unset LD_LIBRARY_PATH became '$(bash -c "$show")'"
[[ $(LD_LIBRARY_PATH=/opt/lib bash -c "$show") == "$HOME/.local/lib:/opt/lib" ]] || fail 'existing entries lost'
echo "install_neovim_test: ok"
