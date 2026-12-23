# Reload the selected token for interactive and non-interactive worker shells.
# Keep token reads out of xtrace and avoid leaking temporary variables.
() {
  setopt localoptions noxtrace bare_glob_qual
  # `ai-acct exec --account` marks the token it bound. The mark stops matching
  # once anything replaces the token, and the active account applies again.
  [[ -n ${AI_ACCT_BOUND-} && $AI_ACCT_BOUND == "${AI_ACCT_FINGERPRINT-}" ]] && return 0
  local accounts=$HOME/.config/claude-accounts account token
  local -a private
  [[ -r $accounts/active ]] || return 0
  account=$(<$accounts/active)
  # Same name rule as ai-acct.
  [[ $account =~ '^[a-z0-9][a-z0-9_-]{0,31}$' ]] || { unset CLAUDE_CODE_OAUTH_TOKEN AI_ACCT_FINGERPRINT; return 0; }
  # Same file rule as ai-acct: a regular file with mode 600.
  private=($accounts/$account.token(N.f600))
  (( $#private )) && [[ -r $accounts/$account.token ]] || {
    unset CLAUDE_CODE_OAUTH_TOKEN AI_ACCT_FINGERPRINT
    return 0
  }
  token=$(<$accounts/$account.token)
  # Same token rule as ai-acct.
  [[ $token =~ '^[A-Za-z0-9._~+/=-]+$' ]] || { unset CLAUDE_CODE_OAUTH_TOKEN AI_ACCT_FINGERPRINT; return 0; }
  unset CLAUDE_CONFIG_DIR ANTHROPIC_API_KEY
  export CLAUDE_CODE_OAUTH_TOKEN=$token
  # Same fingerprint as ai-acct; Claude Code hides the token from statuslines.
  local fp
  fp=$(print -rn -- "ai-acct-statusline:$token" | { sha256sum 2>/dev/null || shasum -a 256 })
  export AI_ACCT_FINGERPRINT=${fp%% *}
}
