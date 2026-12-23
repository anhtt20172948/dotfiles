# tmux config

Modular dotfile-based tmux configuration. Provision server tools through
[workflow](https://github.com/anhtt20172948/workflow); this repository links
configuration with `install.sh`.

## Structure

```
~/.tmux.conf                    → source-file + TPM bootstrap
~/.config/tmux/
├── options.conf                → terminal, history, base settings
├── keymaps.conf                → navigation, resize, copy-mode, utils
├── plugins.conf                → TPM plugin list (7 plugins)
├── plugins/tmux-which-key/     → config.yaml: the `prefix Space` key-hint menu
├── status.conf                 → status bar, tab icons, pane borders + ANSI-colour theme
├── popup.conf                  → shared popup dimensions + keybinds
├── hooks.conf                  → pane-focus status refresh
├── navigation.conf             → vim-tmux-navigator mappings
├── monitor.conf                → Monitor Center config
├── ai-popup.conf               → minimal config for persistent AI sessions
└── scripts/
    ├── fzf-colors.sh           → the one fzf --color spec every picker shares
    ├── ai-lib.sh               → shared helpers for the ai-* scripts
    ├── ai-picker.sh            → fzf picker + previews for AI coding CLIs
    ├── ai-sessions.sh          → per-tool new, live and saved session picker
    ├── persistent-ai.sh        → persistent, per-project AI popup controller
    ├── ai-status.sh            → status-bar segment: live agent count
    ├── status-context.sh       → status-bar segment: git branch/dirty + SSH host
    ├── ai-workflow.sh          → agent workflow menu (treehouse/no-mistakes/gnhf/firstmate)
    ├── firstmate-lib.sh        → firstmate launch helpers: live primary, window and session lookup
    ├── ai-account.sh           → Claude account manager (prefix E)
    ├── crew-view.sh            → firstmate fleet overview and worker picker
    ├── monitor-lib.sh          → shared helpers for the two monitor scripts
    ├── monitor.sh              → system monitor launcher (fzf menu)
    ├── monitor-preview.sh      → monitor live preview pane
    ├── file-finder.sh          → fd + fzf → nvim
    ├── grep-finder.sh          → rg + fzf → nvim (exact line)
    ├── sesh-picker.sh          → sesh + fzf session picker
    └── rename-window.sh        → popup window rename prompt
```

`~/.config/extrakto/extrakto.conf` (outside this directory) adds the git-hash
and IPv4 filters to extrakto.

There is no `theme.conf` - the theme lives in `status.conf` and uses ANSI colour
names only (`green`, `brightblack`, `default`, ...), never hex. tmux therefore
follows the terminal palette (kitty, and through it DMS) live and looks the same
over SSH. The fzf pickers do the same: they share one ANSI-slot `--color` spec
(`PICKER_FZF_COLORS` in `scripts/fzf-colors.sh`, also the shell's
`~/.config/fzf/fzfrc`) with `bg:-1`, so kitty's opacity shows through. tmux 3.8's
built-in theme is set to `terminal`, and menus and copy-mode matches use the same
slots (cyan = DMS primary). `options.conf` also enables kitty terminal-features and extended keys.

## Load order

`.tmux.conf` sources the modules in this order, then runs TPM:

```
options → keymaps → plugins → status → popup → hooks → navigation → TPM
```

TPM runs in the background (`run -b`); nothing in the config depends on plugin
load order because no plugin owns styling.

Two consequences worth remembering when editing:

- **`popup.conf` wins over `keymaps.conf`** for any key bound in both. Check
  `tmux list-keys -T prefix` after adding a binding.
- **Plugins load last and in the background**, so options a plugin also sets
  (e.g. `copy-mode-vi y` from tmux-yank) are overwritten by the plugin.

## Status bar and panes

The bar sits at the **top** (nvim's lualine owns the bottom row).

```
 main │  dir │ [COPY] [SYNC]      0 │ 1 󰣀: ssh │ 2  │ 3 󰚩      ⎇ branch ⇡1 ⇣2 ●  󰘩 2
 ^session ^cwd ^mode flags          ^window tabs with program icon    ^git / SSH / agents
```

- **Session** turns red while the prefix is pending.
- **COPY** (black on yellow) shows while the pane is in copy-mode or any other
  mode that swallows keys; **SYNC** (black on red) shows while
  `synchronize-panes` is on, because every keystroke then goes to every pane.
- **Git** - branch, `⇡`/`⇣` ahead/behind, and `●` when the working tree is dirty,
  for the focused pane's directory (`scripts/status-context.sh`). Nothing is
  printed outside a repository. tmux runs the script in the background once per
  `status-interval`, so a redraw never waits on `git`.
- **SSH host** - the destination of the `ssh` running in the focused pane; when
  the tmux server itself lives behind SSH, that machine's short host name.
- **AI agents** - live count on the ai-popup server (idle: nothing).
- **Tabs** - a Nerd Font icon from the window's foreground command (nvim, git,
  ssh, python, node, claude/codex, shells, ...). The rules are the
  `@tab_icon_N` chain in `status.conf`, lowest priority first; auto-named
  windows still render as a bare index. Needs tmux >= 3.2, older servers keep
  plain tabs.
- The active pane's border gets arrows on top of the cyan colour
  (`pane-border-indicators`, tmux >= 3.3). Each pane's border label keeps its
  command; the status bar no longer repeats it.
- Date, clock, battery and online state are not shown: the desktop bar already
  has them (tmux-battery and tmux-online-status were removed).

Styles inside `#{?...}` must spell their commas as `#,`
(`#[bg=red#,fg=black]`); the `#{#[...]}` wrapper applies no style on tmux 3.8.

## Keybinds

Prefix is the default `C-b`.

`C-b Space` opens a grouped **key-hint menu** (tmux-which-key) listing the popup
and workflow bindings below: AI agents, find/jump, tools, panes, windows,
session. Entries show the direct key, e.g. `Lazygit  (prefix g)`. It replaces
the default `next-layout` on `Space`. The menu is
`plugins/tmux-which-key/config.yaml`; its popup commands mirror `popup.conf`, so
change both together. The plugin rebuilds it on `prefix r`. Commands in it must
not contain single quotes (`tests/tmux_config_test.sh` checks this).

`C-b Tab` opens **hint-based copy** (extrakto): fuzzy-pick a URL, path, git hash,
IPv4, quoted string or word from the visible text of the window's panes; `Enter`
copies it, `Tab` inserts it at the cursor, `Ctrl-F` cycles filters. It replaces
tmux 3.8's default `Tab` binding.

`C-b a` opens the tool picker, then that tool's session list. It is the browse
path, and the only route to `New session`. `C-b A` is the fast path: it attaches
the most recently used live agent for this project in one keystroke, and falls
back to `C-b a` when nothing is running.

Each session list begins with `New session`, followed by the live and saved
conversations for the current project. New sessions are independent; selecting a
live one attaches it, and selecting a saved one resumes it.

`Esc` always means *back*: it returns from a session list to the tool picker,
and closes the popup from the tool picker itself.

In a session list, `Ctrl-x` stops one running session while preserving its
history, and `Ctrl-d` confirms before deleting a saved history (to the trash, not
`rm`). Everything else is `Ctrl-j`/`Ctrl-k` to move and `Enter` to pick —
deliberately few keys, so there is nothing to memorise.

#### Leaving the popup

`Esc` or `C-b d` closes the popup and leaves the agent running.

`Esc` is a **root-table** binding (`bind-key -n`), which means tmux consumes it
and the agent never receives it. That is a deliberate tradeoff, chosen for
one-key close: you give up `Esc` as an interrupt and `Esc Esc` as Claude's
rewind.

What keeps that acceptable is that **`Ctrl-c` is not bound and passes straight
through**, and both Codex and Claude Code treat it as an interrupt — so a
running agent is still stoppable from inside the popup, just with a different
key. If you ever reconsider this binding, weigh it against that fact rather than
against "you cannot interrupt the agent at all", which is not the case.

`M-Escape` would be no use as a middle ground: most terminals send Alt as an ESC
prefix, so it arrives as `Esc Esc` — exactly the rewind chord.

This is also why `escape-time` is 25ms rather than 10 in `ai-popup.conf`. With
`Esc` bound, tmux must wait that long to distinguish a bare `Esc` from the start
of an Alt/CSI sequence; too low and an arrow key or Alt chord gets split, which
here causes a **spurious detach** rather than a merely garbled keystroke.

#### Reaping

Agents are persistent by design, so nothing removes them automatically, and they
do accumulate — a few rounds of experimenting leaves orphans behind.

`Ctrl-x` in a session list stops them one at a time. For a bulk sweep, set
`AI_POPUP_TTL_DAYS` to a positive number and sessions neither attached to nor
printing anything for that many days are pruned when the popup opens; it
defaults to `0` (disabled) because silently killing a long-running agent should
be an explicit choice. Attached sessions are never pruned. Failing both, `tmux -L ai-popup kill-server` clears
the lot.

### Popups

| Key | Action |
|-----|--------|
| `a` | AI picker — tool, then session list (the only path to `New session`) |
| `A` | Quick-attach the most recently used live agent for this project |
| `F` | Agent workflow menu - see [Agent workflow](#agent-workflow) |
| `N` | no-mistakes pipeline TUI |
| `C` | Firstmate fleet overview and worker picker (replaces customize-mode) |
| `g` | Lazygit |
| `G` | Lazydocker |
| `B` | Install dev tools in a running container; Enter closes the result summary |
| `b` | Btop / Htop |
| `M` | Monitor Center |
| `f` | File finder (fd) |
| `/` | Grep search (rg) |
| `s` | Sesh session picker (replaces default `choose-tree`) |
| `T` | Scratchpad session toggle |
| `Space` | Key-hint menu (tmux-which-key) |
| `Tab` | Copy a URL, path, hash, IP... from the screen (extrakto) |

### Panes & windows

| Key | Action |
|-----|--------|
| `h` `j` `k` `l` | Select pane left/down/up/right |
| `H` `J` `K` `L` | Resize pane by 3 (repeatable) |
| `m` | Toggle zoom |
| `\|` / `-` | Split horizontal / vertical (keeps cwd) |
| `c` | New window (keeps cwd) |
| `<` / `>` | Swap pane up / down |
| `W` | Kill window (asks first) |
| `,` | Rename window (popup) |
| `R` | Rename session |

### Utils

| Key | Action |
|-----|--------|
| `r` | Reload config |
| `S` | Toggle synchronize-panes |
| `C-l` | Clear screen + scrollback |

### Copy mode (vi)

| Key | Action |
|-----|--------|
| `v` | Begin selection |
| `C-v` | Rectangle toggle |
| `y` | Copy (bound by tmux-yank → `wl-copy`) |

### Root table

`C-h` `C-j` `C-k` `C-l` and `C-Left` `C-Down` `C-Up` `C-Right` navigate panes and
pass through to Neovim, via vim-tmux-navigator.

## Agent workflow

`prefix F` opens `scripts/ai-workflow.sh`, a menu over
[kunchenguid](https://github.com/kunchenguid)'s agent tools. Install them with
`~/.local/bin/install_agent_workflow` (pinned versions, idempotent, `--update`
to reinstall); their global configs are linked from this repo by `install.sh`
(`~/.config/treehouse/config.toml`, `~/.no-mistakes/config.yaml`,
`~/.gnhf/config.yml`).

| Entry | Runs | Where |
|-------|------|-------|
| New worktree shell | `treehouse get` - a pooled worktree, returned to the pool on exit | new window |
| Worktree pool status | `treehouse status` | popup |
| Push through no-mistakes | `git push no-mistakes <branch>` (offers `no-mistakes init` first) | popup |
| no-mistakes pipelines | the no-mistakes TUI (also `prefix N`) | popup |
| gnhf: overnight loop | `gnhf --worktree --max-iterations $AI_GNHF_MAX_ITERATIONS` (default 20) | new window |
| firstmate | focus an existing `firstmate` window, or choose `claude` / `codex` to start in `~/.local/share/firstmate` | window 1 of the `firstmate` session |
| crew | fleet overview and fzf list of `fm-*` workers (also `prefix C`) | popup |

Each action also runs directly - `ai-workflow.sh gnhf "<goal>"` - which is how
Neovim's `<leader>ag` / `<leader>aF` reuse it.

Notes:

- `prefix C` (or `prefix F` → crew) shows firstmate's fleet table in the preview
  pane below the worker list; `Ctrl-p` peeks at the highlighted worker's screen
  (read-only) and `Ctrl-o` returns to the fleet table. Enter switches to the selected worker in the `firstmate`
  session. No keys are sent to workers. `FIRSTMATE_DIR`, or else `FM_HOME`,
  overrides the default `~/.local/share/firstmate` checkout; missing installations, sessions and workers
  show a message. The same view runs directly with `ai-workflow.sh crew`.
- Everything runs on the **host**. The Docker location picker of `prefix a` does
  not apply: these tools spawn the agent CLI themselves, in host worktree paths.
- AXI skills (`gh-axi`, `chrome-devtools-axi`, `lavish-axi`) are installed as
  skills only - `<tool> setup hooks` is skipped on purpose so they do not add
  SessionStart hooks on top of ECC's.
- `prefix F` → firstmate switches into the `firstmate` session, placing the
  orchestrator and its `fm-*` crew windows together in `prefix w`. The window that
  runs this home's live primary (the process holding `state/.lock`, judged by
  firstmate's own `bin/fm-session-lock-lib.sh`; under any window name) is focused.
  A name alone is not enough: a dead pane, a shell-only pane or an unrelated
  window named `firstmate` leads to recovery. A live primary outside tmux is
  never doubled: a Claude background session (`claude --bg`, the agent view) is
  opened with `claude attach ID` in the `firstmate` window, which later launches
  focus; any other owner is reported in the popup with its PID. When the
  session already exists, an idle single-pane shell or a dead `firstmate` pane
  at index 1 is reused; occupied windows (including all `fm-*` windows) are
  shifted to preserve their processes.
- When starting a new first mate, an fzf picker offers installed `claude` and
  `codex` CLIs. The rows are usable at once; the header shows `Quota …` until
  the all-model quota from `quota-axi --json` (capped at five seconds) arrives
  in the background as `NN% left` per agent, or `quota ?` when missing,
  unreadable, stale or timed out. The default is Claude; if Codex has the higher
  remaining percentage and the cursor is still on the first row, it moves to
  Codex. A single installed CLI skips this step.
- A Session picker follows. When the home has a native session, `Resume last
  Firstmate session` comes first (the default) and the launch resumes that exact
  session by id (`claude --resume ID`, `codex resume -C HOME ID`), not whichever
  `--continue`/`--last` would pick; `New Firstmate session` is always offered.
  Lookup reads only bounded transcript metadata.
- For Claude, an account picker follows. It offers every account from
  `ai-acct list` (`~/.config/claude-accounts/NAME.token`), active first;
  when none exist it reports the missing setup instead of launching.
  The pane runs `ai-acct exec --account NAME claude ...`: it reads that named
  token itself at launch, so a concurrent `ai-acct use` cannot change it, and
  no token is in the command string. Only after the Firstmate pane is created
  does the launcher run `ai-acct use NAME`, so crew windows and new panes follow
  the picked account; a failed launch leaves the selector and tmux environment
  untouched. If that update fails after the pane exists, the launcher still
  switches to Firstmate and shows a warning. All accounts share Claude history/config.
- Model and effort pickers follow, each with `default` first to preserve CLI
  configuration. Claude offers `opus`, `sonnet`, `haiku` and efforts `low`,
  `medium`, `high`, `xhigh`, `max`. Codex reads visible models and their supported
  efforts from `codex debug models` (five-second cap); on failure it offers the top-level
  model in `~/.codex/config.toml` and `low`, `medium`, `high`, `xhigh` efforts.
  Choosing `opus` and `high` launches `claude --model opus --effort high`.
  Codex uses `-m MODEL` and `-c model_reasoning_effort=LEVEL`; defaults add no
  flags. Esc at any step cancels without launching. Existing firstmate windows
  jump directly without any prompts.
- `AI_FIRSTMATE_AGENT=claude` or `codex` skips only the agent picker.
- **prefix E** (`ai-account.sh`) uses, adds, replaces the token of, renames or
  removes Claude accounts; each account line includes its remaining-quota bar
  (colored by level, names aligned) and the selected account is marked active.
  Old readings carry their age; a throttled usage API shows
  `could not read quota` instead of an empty bar when nothing was ever read.
  Tokens are typed hidden straight into `ai-acct`. Quota is cached and refreshed in the background so fzf never
  waits; the first open may show `unknown` or an older reading, so reopen after
  the refresh (caching details in the linked section below).
  **prefix Q** shows Claude/Codex quota using the active one. Running processes
  retain their token. See
  [token setup and migration](../../README.md#claude-account-switching).
- firstmate runs from its own checkout with its own `AGENTS.md`, which applies
  only inside firstmate's sessions. Global agent rules are covered in the
  [top-level README](../../README.md#agent-settings).
- `no-mistakes`, `gnhf` and `firstmate` need `gh` logged in to open PRs.
- All binaries, including `gnhf` (npm, `--prefix ~/.local`), go to
  `~/.local/bin`. The installer warns if another `gnhf` (e.g. an nvm global)
  shadows the pinned one on `$PATH`.

## Requirements

- tmux ≥ 3.3 (`display-popup` needs 3.2, `allow-passthrough` needs 3.3,
  `extended-keys-format csi-u` needs 3.5, guarded so older servers still load). Developed against 3.8.
- `fzf` ≥ 0.56 (`--accept-nth`), `fd`, `rg`, `bat`, `jq`, `sqlite3`, `sesh` —
  for the finder/picker scripts
- `lazygit`, `lazydocker`, `btop` (or `htop`) — for the popups
- `codex`, `opencode`, `claude` — for the AI coding picker. All three are
  optional and independent; a missing one is shown as *not installed*.
- TPM (auto-bootstrapped on first launch)
- `python3` for the key-hint menu (tmux-which-key builds it from YAML with its own
  vendored pyyaml) and for extrakto (with `fzf`). In XDG mode the which-key plugin
  calls `realpath --relative-to`. On macOS, `install.sh` installs Homebrew
  coreutils and tmux adds its `libexec/gnubin` to the plugin environment. The
  workflow-only `install_agent_workflow` setup installs the same prerequisite.
  extrakto was picked over tmux-fingers because fingers 2.x ships a prebuilt
  binary with no linux aarch64 build.
- Neither new plugin publishes release tags, so TPM tracks their default branch
  (TPM can pin a branch or tag, not a commit).
- A Nerd Font in the terminal, for the status and tab icons.

### Two invariants in the AI scripts

**`ai-sessions.sh` stdout is a machine channel, not a screen.** The controller
runs it as `selection=$(ai-sessions.sh --tool X)` and parses the single
`action<TAB>tool<TAB>value` line it prints, so every prompt, message and screen
clear must go to stderr. Getting this wrong is not a cosmetic bug: the UI text
lands in `$selection`, its escape sequences parse as the action field, and the
next selection dies with *"invalid AI session selection"*. The give-away is
`Continue? [y/N]   Press any key to return...` sharing one line — that is
`read -p` (stderr, visible) with everything around it (stdout, swallowed).

**A live session is only deduplicated once its conversation id is known.** The
list is joined from two independent sources — tmux (live) and the tool's own store
(saved) — on `@ai_popup_session_id`. A session started as `New session` cannot
have that id at birth: only the agent knows it, and it is assigned after launch.
Until `link_new_session` in `ai-sessions.sh` pairs them up, one conversation shows
twice, and picking the saved copy would start a *second* agent on it. That
pairing declines whenever the match is not unambiguous, because a wrong guess
would point `Ctrl-d` at the wrong history.

**Codex creates `~/.codex/sessions/` lazily**, on the first real conversation, and
nests rollouts under `YYYY/MM/DD/` — hence `ai_recent_files "$HOME/.codex/sessions" 6`.
An empty Codex list on a machine you have not yet held a Codex conversation on is
therefore expected, not broken. Ignore the `thread history DB` line in
`codex doctor`: it stays missing even after real conversations, so it is not the
history store.

### Shell and userland

`scripts/` is shellcheck-clean at the strictest severity, and that is meant to
stay an invariant:

```sh
shellcheck --shell=bash -x --severity=style scripts/*.sh   # must exit 0
```

`-x` is required so the `source=` directives resolve; without it every `$AI_*`
reports SC2154. Each sourcing script also carries `# shellcheck
source-path=SCRIPTDIR`, which is what makes the command above work from any
directory — `source=./ai-lib.sh` alone resolves relative to the *current* one, so
it passes from inside `scripts/` and fails from the repo root.

The two sourced libraries carry a file-level `# shellcheck disable=SC2034`, since
from a single-file view every variable they define looks unused. One trap when
writing those comments: a line may not *begin* with `# shellcheck` even in prose,
or it is parsed as a malformed directive and takes down every file that sources
it.

**bash 3.2 is the floor, not bash 4+**, because that is what stock macOS ships
as `/bin/bash` and dotfiles get cloned before Homebrew exists. Verify with
`/bin/bash -n scripts/*.sh` on macOS, and keep these out of the scripts:

- `declare -A`, `mapfile`/`readarray`, `${x^}`, `${x,,}`
- expanding a possibly-empty array without `:-` under `set -u`

The `ai-*` scripts are also GNU-userland-free. `date -d`, `find -printf`, `stat -c`
and `timeout` are all GNU-only and every one of them used to fail silently on
macOS, so `ai-lib.sh` probes for the flavour once and provides `ai_fmt_epoch`,
`ai_iso_to_epoch`, `ai_recent_files`, `ai_run_limited` and `ai_trash` instead —
no `coreutils` needed. `ai_run_limited` falls back to a `perl` alarm rather than a
backgrounded `sleep`, because a watchdog holding the command-substitution pipe
open would make every call block for the full timeout. Note that
`ai_iso_to_epoch` parses through `jq`, not `date -j -f`: BSD `date` reads the
string in `$TZ` and would be off by the local UTC offset on the `Z`-suffixed
timestamps both Codex and Claude write. No `coreutils` dependency is needed or
wanted.
