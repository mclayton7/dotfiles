#!/usr/bin/env bash
# Run all tests: tests/run.sh        Run some: tests/run.sh config_data secrets_guard
set -uo pipefail
source "$(dirname "$0")/lib.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

test_config_data() {
  local out
  out="$(chezmoi --source "$REPO" --config "$EMPTY_CFG" --config-format toml execute-template --init \
    --promptString "Your full name (for git)=A,Personal email (for git)=p@x,Work email (for git)=w@x" --promptBool "Is this a work machine=true" \
    < "$REPO/.chezmoi.toml.tmpl")" || { echo "  FAIL: render error"; return 1; }
  assert_contains "$out" 'email = "w@x"' &&
  assert_contains "$out" 'work = true' &&
  assert_contains "$out" 'os = "darwin"' &&
  assert_contains "$out" 'wsl = false' || return 1
  # .ps1 scripts must run under PowerShell 7 (pwsh), not Windows PowerShell 5.1
  assert_contains "$out" '^\[interpreters\.ps1\]' && assert_contains "$out" 'command = "pwsh"' || return 1
  out="$(chezmoi --source "$REPO" --config "$EMPTY_CFG" --config-format toml execute-template --init \
    --promptString "Your full name (for git)=A,Personal email (for git)=p@x,Work email (for git)=w@x" --promptBool "Is this a work machine=false" \
    < "$REPO/.chezmoi.toml.tmpl")"
  assert_contains "$out" 'email = "p@x"' && assert_contains "$out" 'work = false'
}

test_secrets_guard() {
  local r="$TMP/guard"
  git clone -q "$REPO" "$r" 2>/dev/null || { echo "  FAIL: clone"; return 1; }
  cp -R "$REPO/hooks" "$r/" 2>/dev/null
  git -C "$r" config core.hooksPath hooks
  git -C "$r" config user.email t@t; git -C "$r" config user.name t
  mkdir -p "$r/private_dot_ssh" "$r/dot_config/gh"
  printf -- '-----BEGIN OPENSSH %s KEY-----\nabc\n' PRIVATE > "$r/private_dot_ssh/private_id_ed25519"
  git -C "$r" add private_dot_ssh
  if git -C "$r" commit -qm key >/dev/null 2>&1; then echo "  FAIL: ssh key commit allowed"; return 1; fi
  git -C "$r" reset -q
  echo "oauth_token: x" > "$r/dot_config/gh/hosts.yml"; git -C "$r" add dot_config/gh
  if git -C "$r" commit -qm gh >/dev/null 2>&1; then echo "  FAIL: gh hosts.yml commit allowed"; return 1; fi
  git -C "$r" reset -q; rm -rf "$r/dot_config/gh"
  echo "token = ghp_$(printf 'a%.0s' {1..36})" > "$r/dot_foo"; git -C "$r" add dot_foo
  if git -C "$r" commit -qm tok >/dev/null 2>&1; then echo "  FAIL: github token commit allowed"; return 1; fi
  git -C "$r" reset -q; rm -f "$r/dot_foo"
  echo "[user]" > "$r/dot_gitconfig.tmpl"; git -C "$r" add dot_gitconfig.tmpl
  git -C "$r" commit -qm ok >/dev/null 2>&1 || { echo "  FAIL: harmless commit blocked"; return 1; }
}

test_ignore() {
  local out
  out="$(cd "$REPO" && chezmoi --source "$REPO" --config "$EMPTY_CFG" --config-format toml --destination "$TMP/home" \
    --override-data "$(jq -cn --argjson a "$DEFAULT_DATA" --argjson b "$MAC" '$a*$b')" managed)" || { echo "  FAIL: managed error"; return 1; }
  assert_not_contains "$out" '^(docs|tests|hooks|README\.md|\.superpowers)'
}

# gitcfg <platform-json> <key> — render dot_gitconfig.tmpl for a platform and read one key.
gitcfg() { render dot_gitconfig.tmpl "$1" > "$TMP/gitconfig" && git config -f "$TMP/gitconfig" --get "$2"; }

test_gitconfig() {
  local p
  for p in "$MAC" "$LINUX" "$WSL" "$WIN"; do
    render dot_gitconfig.tmpl "$p" > "$TMP/gitconfig" || { echo "  FAIL: render $p"; return 1; }
    git config -f "$TMP/gitconfig" --list >/dev/null || { echo "  FAIL: unparseable for $p"; return 1; }
    [ "$(gitcfg "$p" user.email)" = "t@example.com" ] || { echo "  FAIL: email $p"; return 1; }
    [ "$(gitcfg "$p" user.name)" = "Test User" ] || { echo "  FAIL: name $p"; return 1; }
    [ "$(gitcfg "$p" init.defaultBranch)" = "main" ] || { echo "  FAIL: defaultBranch $p"; return 1; }
    [ "$(gitcfg "$p" push.autoSetupRemote)" = "true" ] || { echo "  FAIL: autoSetupRemote $p"; return 1; }
    [ "$(gitcfg "$p" filter.lfs.required)" = "true" ] || { echo "  FAIL: lfs $p"; return 1; }
    [ "$(gitcfg "$p" include.path)" = "~/.gitconfig.local" ] || { echo "  FAIL: include $p"; return 1; }
  done
  [ "$(gitcfg "$MAC" core.autocrlf)" = "input" ] && [ "$(gitcfg "$LINUX" core.autocrlf)" = "input" ] &&
  [ "$(gitcfg "$WSL" core.autocrlf)" = "input" ] && [ "$(gitcfg "$WIN" core.autocrlf)" = "true" ] || { echo "  FAIL: autocrlf"; return 1; }
  [ "$(gitcfg "$MAC" credential.helper)" = "osxkeychain" ] || { echo "  FAIL: mac helper"; return 1; }
  [ "$(gitcfg "$WIN" credential.helper)" = "manager" ] || { echo "  FAIL: win helper"; return 1; }
  [ "$(gitcfg "$WSL" credential.helper)" = "/mnt/c/Program\ Files/Git/mingw64/bin/git-credential-manager.exe" ] || { echo "  FAIL: wsl helper: $(gitcfg "$WSL" credential.helper)"; return 1; }
  [ -z "$(gitcfg "$LINUX" credential.helper)" ] || { echo "  FAIL: linux helper set"; return 1; }
  [ "$(gitcfg '{"os":"darwin","work":true,"email":"w@x"}' user.email)" = "w@x" ] || { echo "  FAIL: work email"; return 1; }
  # local overrides win: include must be the last section
  [ "$(render dot_gitconfig.tmpl "$MAC" | grep -E '^\[' | tail -1)" = "[include]" ] || { echo "  FAIL: include not last"; return 1; }
}

test_aliases() {
  local z ps
  z="$(render_str '{{ template "aliases.zsh" . }}' "$MAC")" || { echo "  FAIL: zsh render"; return 1; }
  assert_contains "$z" "^alias ggs='git status'$" &&
  assert_contains "$z" "^alias \.\.='cd \.\.'$" &&
  assert_contains "$z" "^alias ggroot='cd \"\\\$\(git rev-parse --show-toplevel\)\"'$" &&
  assert_contains "$z" "^alias ll='ls -la'$" || return 1
  printf '%s\n' "$z" > "$TMP/a.zsh"; zsh -n "$TMP/a.zsh" || { echo "  FAIL: zsh syntax"; return 1; }
  [ "$(zsh -fc "source $TMP/a.zsh; alias ggds")" = "ggds='git diff --staged'" ] || { echo "  FAIL: zsh alias ggds"; return 1; }
  ps="$(render_str '{{ template "aliases.ps1" . }}' "$WIN")" || { echo "  FAIL: ps render"; return 1; }
  assert_contains "$ps" '^function ggs \{ git status @args \}$' &&
  assert_contains "$ps" '^function ggroot \{ Push-Location \(git rev-parse --show-toplevel\) \}$' &&
  assert_not_contains "$ps" 'function ll ' || return 1
  printf '%s\n' "$ps" > "$TMP/a.ps1"; pwsh_parses "$TMP/a.ps1" || { echo "  FAIL: ps parse"; return 1; }
  [ "$(pwsh -NoProfile -Command ". $TMP/a.ps1; (Get-Command ggds).Definition.Trim()")" = "git diff --staged @args" ] || { echo "  FAIL: ps ggds"; return 1; }
}

test_zshrc() {
  local p out mac lin wsl
  for p in "$MAC" "$LINUX" "$WSL"; do
    out="$(render dot_zshrc.tmpl "$p")" || { echo "  FAIL: render $p"; return 1; }
    printf '%s\n' "$out" > "$TMP/zshrc"; zsh -n "$TMP/zshrc" || { echo "  FAIL: syntax $p"; return 1; }
    assert_contains "$out" 'oh-my-posh init zsh --config' && assert_contains "$out" 'zoxide init zsh' &&
    assert_contains "$out" 'fzf --zsh' && assert_contains "$out" '\.zshrc\.local' &&
    assert_contains "$out" "alias ggs='git status'" && assert_not_contains "$out" 'starship' || return 1
  done
  mac="$(render dot_zshrc.tmpl "$MAC")"; lin="$(render dot_zshrc.tmpl "$LINUX")"; wsl="$(render dot_zshrc.tmpl "$WSL")"
  for pat in '\.rd/bin' 'iterm2_shell_integration' 'docker/completions' '\.dotnet/tools'; do
    assert_contains "$mac" "$pat" && assert_not_contains "$lin" "$pat" && assert_not_contains "$wsl" "$pat" || return 1
  done
  assert_contains "$wsl" 'clip\.exe' && assert_not_contains "$lin" 'clip\.exe' && assert_not_contains "$mac" 'clip\.exe' || return 1
  # zprofile
  out="$(render dot_zprofile.tmpl "$MAC")"; assert_contains "$out" '/opt/homebrew/bin/brew' || return 1
  out="$(render dot_zprofile.tmpl "$LINUX")"; assert_contains "$out" 'linuxbrew' && assert_not_contains "$out" '/opt/homebrew' || return 1
  # Review Focus 1: no tools installed -> shell still starts cleanly
  local h="$TMP/barehome"; mkdir -p "$h"
  printf "%s\n" "$mac" > "$h/.zshrc"   # no .zprofile: it would put Homebrew tools back on PATH
  out="$(env -i HOME="$h" PATH=/usr/bin:/bin ZDOTDIR="$h" TERM=xterm zsh -il -c 'echo ok' 2>&1)"
  [ "$out" = "ok" ] || { echo "  FAIL: bare shell output: $out"; return 1; }
  # oh-my-zsh external: unix only, git-repo
  out="$(render .chezmoiexternal.toml.tmpl "$MAC")"; assert_contains "$out" '\.oh-my-zsh' && assert_contains "$out" 'git-repo' || return 1
  out="$(render .chezmoiexternal.toml.tmpl "$WIN")"; assert_not_contains "$out" 'oh-my-zsh' || return 1
  jq -e . "$REPO/dot_config/oh-my-posh/theme.omp.json" >/dev/null || { echo "  FAIL: theme json"; return 1; }
}

# tmux_loads <file> — exit 0 if tmux sources the file without errors (isolated server).
tmux_loads() {
  local sock="chezmoi-test-$$" rc
  tmux -L "$sock" -f /dev/null new-session -d \; source-file "$1" >/dev/null 2>&1; rc=$?
  tmux -L "$sock" kill-server >/dev/null 2>&1
  return $rc
}

test_tmux() {
  local p out
  printf 'set -g not-a-real-option on\n' > "$TMP/bad.conf"
  tmux_loads "$TMP/bad.conf" && { echo "  FAIL: tmux_loads accepts a bad config"; return 1; }
  for p in "$MAC" "$LINUX" "$WSL"; do
    out="$(render dot_tmux.conf.tmpl "$p")" || { echo "  FAIL: render $p"; return 1; }
    printf '%s\n' "$out" > "$TMP/tmux.conf"
    tmux_loads "$TMP/tmux.conf" || { echo "  FAIL: tmux rejects config for $p"; return 1; }
    assert_contains "$out" 'set -g mouse on' || return 1
  done
  assert_contains "$(render dot_tmux.conf.tmpl "$MAC")" 'pbcopy' &&
  assert_contains "$(render dot_tmux.conf.tmpl "$WSL")" 'clip\.exe' &&
  assert_contains "$(render dot_tmux.conf.tmpl "$LINUX")" 'xclip' || return 1
  assert_contains "$(render .chezmoiignore "$WIN")" '^\.tmux\.conf$' &&
  assert_not_contains "$(render .chezmoiignore "$MAC")" '^\.tmux\.conf$'
}

PS_PROFILE="dot_config/powershell/profile.ps1.tmpl"
PS_STUB="run_onchange_after_20-powershell-profile-stub.ps1.tmpl"

test_pwsh_profile() {
  local out
  out="$(render "$PS_PROFILE" "$WIN")" || { echo "  FAIL: render"; return 1; }
  printf '%s\n' "$out" > "$TMP/profile.ps1"
  pwsh_parses "$TMP/profile.ps1" || { echo "  FAIL: parse"; return 1; }
  assert_contains "$out" 'oh-my-posh init pwsh --config' && assert_contains "$out" 'theme\.omp\.json' &&
  assert_contains "$out" 'zoxide init powershell' && assert_contains "$out" "PSReadlineChordReverseHistory 'Ctrl\+r'" &&
  assert_contains "$out" "PSReadlineChordProvider 'Ctrl\+t'" && assert_contains "$out" 'local\.ps1' &&
  assert_contains "$out" 'function ggs \{ git status @args \}' || return 1
  # Review Focus 4: identical on work and personal machines (OneDrive syncs this file)
  render "$PS_PROFILE" '{"os":"windows","work":true,"email":"w@x","name":"W"}' > "$TMP/p_work.ps1"
  render "$PS_PROFILE" '{"os":"windows","work":false,"email":"p@x","name":"P"}' > "$TMP/p_home.ps1"
  cmp -s "$TMP/p_work.ps1" "$TMP/p_home.ps1" || { echo "  FAIL: work/personal profiles differ"; return 1; }
  # Review Focus 1: loads with no tools installed and prints nothing to stderr
  out="$(env -i HOME="$TMP/pshome" PATH=/usr/bin:/bin "$(command -v pwsh)" -NoProfile -NonInteractive -Command ". '$TMP/profile.ps1'" 2>&1)"
  [ -z "$out" ] || { echo "  FAIL: bare profile output: $out"; return 1; }
  # only applied on Windows
  assert_not_contains "$(render .chezmoiignore "$WIN")" '^\.config/powershell' &&
  assert_contains "$(render .chezmoiignore "$MAC")" '^\.config/powershell' || return 1
  assert_not_contains "$(render .chezmoiignore "$WIN")" "^${PS_STUB%.tmpl}$" &&
  assert_contains "$(render .chezmoiignore "$MAC")" "^${PS_STUB%.tmpl}$"
}

# The stub at $PROFILE (OneDrive-redirected Documents on Windows) only dot-sources the real profile.
test_pwsh_stub() {
  local h="$TMP/stubhome" pwsh prof
  pwsh="$(command -v pwsh)"; mkdir -p "$h"
  render "$PS_STUB" "$WIN" > "$TMP/stub.ps1" || { echo "  FAIL: render"; return 1; }
  pwsh_parses "$TMP/stub.ps1" || { echo "  FAIL: parse"; return 1; }
  prof="$(env HOME="$h" "$pwsh" -NoProfile -Command '$PROFILE')"
  mkdir -p "$(dirname "$prof")"; echo 'Write-Host old' > "$prof"
  env HOME="$h" "$pwsh" -NoProfile -NonInteractive -File "$TMP/stub.ps1" >/dev/null || { echo "  FAIL: stub script errored"; return 1; }
  assert_contains "$(cat "$prof")" '\.config/powershell/profile\.ps1' &&
  assert_not_contains "$(cat "$prof")" 'Write-Host old' || return 1
  ls "$h"/.dotfiles-backup/*/Microsoft.PowerShell_profile.ps1 >/dev/null 2>&1 || { echo "  FAIL: old profile not backed up"; return 1; }
  local before; before="$(cat "$prof")"
  env HOME="$h" "$pwsh" -NoProfile -NonInteractive -File "$TMP/stub.ps1" >/dev/null
  [ "$(cat "$prof")" = "$before" ] && [ "$(ls -d "$h"/.dotfiles-backup/* | wc -l | tr -d ' ')" = 1 ] || { echo "  FAIL: second run not a no-op"; return 1; }
}

# --- runner ---
ALL=$(declare -F | awk '{print $3}' | grep '^test_' | sed 's/^test_//')
SEL="${*:-$ALL}"
pass=0; fail=0
for t in $SEL; do
  CURRENT_TEST=$t
  if "test_$t"; then echo "PASS $t"; pass=$((pass+1)); else echo "FAIL $t"; fail=$((fail+1)); fi
done
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
