#!/usr/bin/env bash
# Run all tests: tests/run.sh        Run some: tests/run.sh config_data secrets_guard
set -uo pipefail
source "$(dirname "$0")/lib.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

test_config_data() {
  local out
  out="$(chezmoi --source "$REPO" --config "$EMPTY_CFG" --config-format toml execute-template --init \
    --promptString "Your full name (for git)=A,Personal email (for git)=p@x,Work email (for git)=w@x,Self-hosted GitLab hosts for git over HTTPS (space-separated; blank for none)=gitlab.example.com" --promptBool "Is this a work machine=true,Start or attach tmux in every new shell=true" \
    < "$REPO/.chezmoi.toml.tmpl")" || { echo "  FAIL: render error"; return 1; }
  assert_contains "$out" 'email = "w@x"' &&
  assert_contains "$out" 'work = true' &&
  assert_contains "$out" 'os = "(darwin|linux)"' &&
  assert_contains "$out" 'wsl = (true|false)' &&
  assert_contains "$out" 'tmux_autostart = true' &&
  assert_contains "$out" 'gitlab_hosts = "gitlab.example.com"' &&
  assert_contains "$out" "^sourceDir = \"$REPO\"" || return 1
  # .ps1 scripts must run under PowerShell 7 (pwsh), not Windows PowerShell 5.1
  assert_contains "$out" '^\[interpreters\.ps1\]' && assert_contains "$out" 'command = "pwsh"' || return 1
  out="$(chezmoi --source "$REPO" --config "$EMPTY_CFG" --config-format toml execute-template --init \
    --promptString "Your full name (for git)=A,Personal email (for git)=p@x,Work email (for git)=w@x,Self-hosted GitLab hosts for git over HTTPS (space-separated; blank for none)=gitlab.example.com" --promptBool "Is this a work machine=false,Start or attach tmux in every new shell=false" \
    < "$REPO/.chezmoi.toml.tmpl")"
  assert_contains "$out" 'email = "p@x"' && assert_contains "$out" 'work = false' && assert_contains "$out" 'tmux_autostart = false'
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
  printf 'Host *\n  AddKeysToAgent yes\n' > "$r/private_dot_ssh/private_config.tmpl"; git -C "$r" add private_dot_ssh/private_config.tmpl
  git -C "$r" commit -qm sshcfg >/dev/null 2>&1 || { echo "  FAIL: ssh config commit blocked"; return 1; }
  echo "oauth_token: x" > "$r/dot_config/gh/hosts.yml"; git -C "$r" add dot_config/gh
  if git -C "$r" commit -qm gh >/dev/null 2>&1; then echo "  FAIL: gh hosts.yml commit allowed"; return 1; fi
  git -C "$r" reset -q; rm -rf "$r/dot_config/gh"
  mkdir -p "$r/private_dot_config/glab-cli"
  echo "token: x" > "$r/private_dot_config/glab-cli/private_config.yml"; git -C "$r" add private_dot_config/glab-cli
  if git -C "$r" commit -qm glab >/dev/null 2>&1; then echo "  FAIL: glab config.yml commit allowed"; return 1; fi
  git -C "$r" reset -q; rm -rf "$r/private_dot_config/glab-cli"
  echo "token = glpat-$(printf 'a%.0s' {1..20})" > "$r/dot_foo"; git -C "$r" add dot_foo
  if git -C "$r" commit -qm glpat >/dev/null 2>&1; then echo "  FAIL: gitlab token commit allowed"; return 1; fi
  git -C "$r" reset -q; rm -f "$r/dot_foo"
  echo "token = ghp_$(printf 'a%.0s' {1..36})" > "$r/dot_foo"; git -C "$r" add dot_foo
  if git -C "$r" commit -qm tok >/dev/null 2>&1; then echo "  FAIL: github token commit allowed"; return 1; fi
  git -C "$r" reset -q; rm -f "$r/dot_foo"
  echo "export LITELLM_API_KEY=\"sk-$(printf 'b%.0s' {1..22})\"" > "$r/dot_foo"; git -C "$r" add dot_foo
  if git -C "$r" commit -qm sk >/dev/null 2>&1; then echo "  FAIL: sk- key commit allowed"; return 1; fi
  git -C "$r" reset -q
  echo "run the task-runner-configuration-helper-script" > "$r/dot_foo"; git -C "$r" add dot_foo
  git -C "$r" commit -qm words >/dev/null 2>&1 || { echo "  FAIL: 'task-...' text blocked as sk- key"; return 1; }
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
    [ "$(gitcfg "$p" core.editor)" = "nvim" ] || { echo "  FAIL: editor $p"; return 1; }
  done
  [ "$(gitcfg "$MAC" core.autocrlf)" = "input" ] && [ "$(gitcfg "$LINUX" core.autocrlf)" = "input" ] &&
  [ "$(gitcfg "$WSL" core.autocrlf)" = "input" ] && [ "$(gitcfg "$WIN" core.autocrlf)" = "input" ] || { echo "  FAIL: autocrlf"; return 1; }
  [ "$(gitcfg "$MAC" credential.helper)" = "osxkeychain" ] || { echo "  FAIL: mac helper"; return 1; }
  [ "$(gitcfg "$WIN" credential.helper)" = "manager" ] || { echo "  FAIL: win helper"; return 1; }
  [ "$(gitcfg "$WSL" credential.helper)" = "/mnt/c/Program\ Files/Git/mingw64/bin/git-credential-manager.exe" ] || { echo "  FAIL: wsl helper: $(gitcfg "$WSL" credential.helper)"; return 1; }
  [ -z "$(gitcfg "$LINUX" credential.helper)" ] || { echo "  FAIL: linux helper set"; return 1; }
  # GitHub HTTPS goes through gh on every OS (gh auth setup-git's edit is overwritten by apply)
  for p in "$MAC" "$LINUX" "$WSL" "$WIN"; do
    render dot_gitconfig.tmpl "$p" > "$TMP/gitconfig"
    [ "$(git config -f "$TMP/gitconfig" --get-all credential.https://github.com.helper | tail -1)" = "!gh auth git-credential" ] || { echo "  FAIL: gh helper $p"; return 1; }
    # a generic helper listed after the per-host reset would be added back for GitHub
    ! git config -f "$TMP/gitconfig" --name-only --get-regexp '^credential\..*helper$' | sed '1d' | grep -qx credential.helper || { echo "  FAIL: generic helper after gh $p"; return 1; }
  done
  # optional self-hosted GitLab hosts go through glab; absent or blank adds nothing
  render dot_gitconfig.tmpl '{"os":"linux","wsl":true,"gitlab_hosts":"a.example.com, b.example.com  c.example.com"}' > "$TMP/gitconfig"
  for p in a b c; do
    [ "$(git config -f "$TMP/gitconfig" --get-all "credential.https://$p.example.com.helper" | tail -1)" = "!glab auth git-credential" ] || { echo "  FAIL: glab helper $p"; return 1; }
  done
  [ "$(grep -c '^\[credential "https://' "$TMP/gitconfig")" = "5" ] || { echo "  FAIL: extra credential sections"; return 1; }
  assert_not_contains "$(render dot_gitconfig.tmpl "$WSL")" "glab" || return 1
  assert_not_contains "$(render dot_gitconfig.tmpl '{"os":"linux","wsl":true,"gitlab_hosts":""}')" "glab" || return 1
  [ "$(gitcfg "$MAC" pull.ff)" = "only" ] && [ "$(gitcfg "$MAC" fetch.prune)" = "true" ] &&
  [ "$(gitcfg "$MAC" merge.conflictStyle)" = "zdiff3" ] && [ "$(gitcfg "$MAC" rerere.enabled)" = "true" ] &&
  [ "$(gitcfg "$MAC" gpg.format)" = "ssh" ] || { echo "  FAIL: git defaults"; return 1; }
  # pager falls back to less, and add -p to cat, when delta is not installed
  local pager filt; pager="$(gitcfg "$MAC" core.pager)"; filt="$(gitcfg "$MAC" interactive.diffFilter)"
  [ "$(echo hi | env -i PATH=/usr/bin:/bin LESS=FX sh -c "$pager")" = "hi" ] || { echo "  FAIL: pager fallback"; return 1; }
  [ "$(echo hi | env -i PATH=/usr/bin:/bin sh -c "$filt")" = "hi" ] || { echo "  FAIL: diffFilter fallback"; return 1; }
  [ "$(gitcfg '{"os":"darwin","work":true,"email":"w@x"}' user.email)" = "w@x" ] || { echo "  FAIL: work email"; return 1; }
  # local overrides win: include must be the last section
  [ "$(render dot_gitconfig.tmpl "$MAC" | grep -E '^\[' | tail -1)" = "[include]" ] || { echo "  FAIL: include not last"; return 1; }
}

test_git_ignore() {               # work machines also keep CLAUDE.md, AGENTS.md and .claude/ out of repos
  local w p
  w="$(render private_dot_config/git/ignore.tmpl '{"work":true}')"; p="$(render private_dot_config/git/ignore.tmpl '{"work":false}')"
  for x in '^\*\*/\.claude/settings\.local\.json$' '^\.codegraph/$'; do
    assert_contains "$w" "$x" && assert_contains "$p" "$x" || return 1
  done
  assert_contains "$w" '^AGENTS\.md$' && assert_not_contains "$p" '^AGENTS\.md$' || return 1
  assert_contains "$w" '^CLAUDE\.md$' && assert_contains "$w" '^\.claude/$' &&
  assert_not_contains "$p" '^CLAUDE\.md$' && assert_not_contains "$p" '^\.claude/$'
}

test_aliases() {
  local z ps
  z="$(render_str '{{ template "aliases.zsh" . }}' "$MAC")" || { echo "  FAIL: zsh render"; return 1; }
  assert_contains "$z" "^alias ggs='git status'$" &&
  assert_contains "$z" "^alias \.\.='cd \.\.'$" &&
  assert_contains "$z" "^alias ggroot='cd \"\\\$\(git rev-parse --show-toplevel\)\"'$" &&
  assert_not_contains "$z" "^alias ll=" || return 1      # ll lives in .zshrc (eza-aware)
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
    assert_contains "$out" 'starship init zsh' && assert_contains "$out" 'zoxide init zsh' &&
    assert_contains "$out" 'fzf --zsh' && assert_contains "$out" 'examples/completion\.zsh' &&
    assert_contains "$out" '\.zshrc\.local' && assert_contains "$out" 'NVM_DIR/nvm\.sh' &&
    assert_contains "$out" '\.dotnet/tools' && assert_contains "$out" 'STARSHIP_CONFIG="\$HOME/\.config/starship\.toml"' &&
    assert_contains "$out" "alias ggs='git status'" && assert_not_contains "$out" 'oh-my-posh' || return 1
    assert_not_contains "$out" 'tmux new-session' || return 1     # tmux autostart is opt-in
    assert_contains "$out" '^export EDITOR=nvim VISUAL=nvim$' && assert_contains "$out" 'setopt hist_ignore_space' &&
    assert_contains "$out" "alias ll='eza " && assert_contains "$out" "alias ll='ls -la'" &&
    assert_contains "$out" 'zsh-autosuggestions\.zsh' || return 1
    # syntax highlighting is sourced after everything else, including .zshrc.local
    [ "$(grep -n 'zsh-syntax-highlighting\.zsh' <<<"$out" | cut -d: -f1)" -gt "$(grep -n 'zshrc\.local' <<<"$out" | tail -1 | cut -d: -f1)" ] || { echo "  FAIL: syntax highlighting not last"; return 1; }
  done
  mac="$(render dot_zshrc.tmpl "$MAC")"; lin="$(render dot_zshrc.tmpl "$LINUX")"; wsl="$(render dot_zshrc.tmpl "$WSL")"
  for pat in '\.rd/bin' 'iterm2_shell_integration' 'docker/completions'; do
    assert_contains "$mac" "$pat" && assert_not_contains "$lin" "$pat" && assert_not_contains "$wsl" "$pat" || return 1
  done
  assert_contains "$wsl" 'clip\.exe' && assert_not_contains "$lin" 'clip\.exe' && assert_not_contains "$mac" 'clip\.exe' || return 1
  assert_contains "$wsl" '_ZO_EXCLUDE_DIRS' && assert_not_contains "$lin" '_ZO_EXCLUDE_DIRS' && assert_not_contains "$mac" '_ZO_EXCLUDE_DIRS' || return 1
  # tmux autostart when opted in: last real block, after .zshrc.local, skipped inside tmux and VS Code
  out="$(render dot_zshrc.tmpl '{"os":"linux","wsl":true,"tmux_autostart":true}')"
  printf '%s\n' "$out" > "$TMP/zshrc_tmux"; zsh -n "$TMP/zshrc_tmux" || { echo "  FAIL: syntax with tmux autostart"; return 1; }
  assert_contains "$out" 'tmux new-session -A -s main' && assert_contains "$out" 'TERM_PROGRAM" != "vscode"' || return 1
  [ "$(grep -n 'tmux new-session' <<<"$out" | cut -d: -f1)" -gt "$(grep -n 'zshrc\.local' <<<"$out" | tail -1 | cut -d: -f1)" ] || { echo "  FAIL: tmux autostart before .zshrc.local"; return 1; }
  # zprofile
  out="$(render dot_zprofile.tmpl "$MAC")"; assert_contains "$out" '/opt/homebrew/bin/brew' || return 1
  out="$(render dot_zprofile.tmpl "$LINUX")"; assert_contains "$out" 'linuxbrew' && assert_not_contains "$out" '/opt/homebrew' || return 1
  # Review Focus 1: no tools installed -> shell still starts cleanly
  local h="$TMP/barehome"; mkdir -p "$h"
  printf "%s\n" "$mac" > "$h/.zshrc"; cp "$REPO/dot_zshenv" "$h/.zshenv"   # no .zprofile: it would put Homebrew tools back on PATH
  out="$(env -i HOME="$h" PATH=/usr/bin:/bin ZDOTDIR="$h" TERM=xterm zsh -il -c 'echo ok' 2>&1)"
  [ "$out" = "ok" ] || { echo "  FAIL: bare shell output: $out"; return 1; }
  # oh-my-zsh external: unix only, git-repo
  out="$(render .chezmoiexternal.toml.tmpl "$MAC")"; assert_contains "$out" '\.oh-my-zsh' && assert_contains "$out" 'git-repo' || return 1
  assert_contains "$out" 'zsh-users/zsh-autosuggestions\.git' && assert_contains "$out" 'zsh-users/zsh-syntax-highlighting\.git' || return 1
  python3 -c 'import sys, tomllib; tomllib.loads(sys.stdin.read())' <<<"$out" || { echo "  FAIL: externals toml"; return 1; }
  out="$(render .chezmoiexternal.toml.tmpl "$WIN")"; assert_not_contains "$out" 'oh-my-zsh' || return 1
  for p in "$MAC" "$LINUX" "$WSL" "$WIN"; do
    render private_dot_config/starship.toml.tmpl "$p" > "$TMP/starship.toml" &&
    python3 -c 'import sys, json, re, tomllib
raw = open(sys.argv[1], "rb").read().decode(); c = tomllib.loads(raw); os = c["os"]
assert not os["disabled"] and all(os["symbols"][k].strip() for k in ("Ubuntu", "Macos", "Windows"))
assert c["palette"] == json.loads(sys.argv[2])["os"]
assert set(re.findall(r"seg_[a-z]+", raw)) == set(c["palettes"][c["palette"]])' "$TMP/starship.toml" "$p" || { echo "  FAIL: starship.toml $p"; return 1; }
  done
}

# tmux_loads <file> — exit 0 if tmux sources the file without errors (isolated server).
tmux_loads() {
  local sock="chezmoi-test-$$-$RANDOM-$RANDOM" rc   # fresh socket per call: reusing one races the previous kill-server
  tmux -L "$sock" -f /dev/null new-session -d \; source-file "$1" >/dev/null 2>&1; rc=$?
  tmux -L "$sock" kill-server >/dev/null 2>&1
  return $rc
}

# nvm is lazy-loaded: default Node goes on PATH at startup, nvm.sh is sourced on first `nvm`
test_nvm_lazy() {
  local h="$TMP/nvmhome" out v
  mkdir -p "$h/.nvm/alias"
  for v in v18.1.0 v20.2.0 v20.10.0; do mkdir -p "$h/.nvm/versions/node/$v/bin"; done
  echo 'nvm() { echo "real nvm $*"; }' > "$h/.nvm/nvm.sh"
  render dot_zshrc.tmpl "$LINUX" > "$h/.zshrc" || { echo "  FAIL: render"; return 1; }
  nvm_path() { echo "$1" > "$h/.nvm/alias/default"; env -i HOME="$h" PATH=/usr/bin:/bin zsh -fc "source $h/.zshrc; echo \$PATH | cut -d: -f1; nvm use 20; type nvm | head -1" 2>/dev/null; }
  out="$(nvm_path 18)";     assert_contains "$out" '^.*/v18\.1\.0/bin$' || return 1
  out="$(nvm_path v20)";    assert_contains "$out" '^.*/v20\.10\.0/bin$' || return 1   # numeric, not string, sort
  out="$(nvm_path 'lts/*')"; assert_contains "$out" '^.*/v20\.10\.0/bin$' || return 1
  out="$(nvm_path 99)";     assert_contains "$out" '^.*/v20\.10\.0/bin$' || return 1   # unknown alias -> newest
  assert_contains "$out" '^real nvm use 20$' && assert_contains "$out" 'nvm is a shell function' || return 1
  # no nvm installed: no nvm function, PATH untouched
  out="$(env -i HOME="$TMP/nonvm" PATH=/usr/bin:/bin zsh -fc "source $h/.zshrc; whence -w nvm; echo \$PATH" 2>/dev/null)"
  assert_contains "$out" 'nvm: none' && assert_not_contains "$out" 'versions/node'
}

test_tmux() {
  local p out
  printf 'set -g not-a-real-option on\n' > "$TMP/bad.conf"
  tmux_loads "$TMP/bad.conf" && { echo "  FAIL: tmux_loads accepts a bad config"; return 1; }
  for p in "$MAC" "$LINUX" "$WSL"; do
    out="$(render dot_tmux.conf.tmpl "$p")" || { echo "  FAIL: render $p"; return 1; }
    printf '%s\n' "$out" > "$TMP/tmux.conf"
    tmux_loads "$TMP/tmux.conf" || { echo "  FAIL: tmux rejects config for $p"; return 1; }
    assert_contains "$out" 'set -g mouse on' && assert_contains "$out" 'extended-keys on' &&
    assert_contains "$out" 'focus-events on' && assert_contains "$out" 'mode-keys vi' &&
    assert_contains "$out" 'escape-time 10' && assert_contains "$out" 'tmux-256color' &&
    assert_contains "$out" 'base-index 1' && assert_contains "$out" 'pane_current_path' || return 1
  done
  assert_contains "$(render dot_tmux.conf.tmpl "$MAC")" 'pbcopy' &&
  assert_contains "$(render dot_tmux.conf.tmpl "$WSL")" 'clip\.exe' &&
  assert_contains "$(render dot_tmux.conf.tmpl "$LINUX")" 'xclip' || return 1
}

# Neovim config preserves Vim settings and loads local overrides in order
test_neovim_release() {
  local out version arch asset
  version="$(render_str '{{ .neovim.version }}' "$LINUX")" || return 1
  for arch in amd64 arm64; do
    case "$arch" in amd64) asset=x86_64 ;; arm64) asset=arm64 ;; esac
    out="$(render .chezmoiexternal.toml.tmpl "{\"os\":\"linux\",\"chezmoi\":{\"arch\":\"$arch\"}}")" || return 1
    assert_contains "$out" "nvim-$version" &&
    assert_contains "$out" "nvim-linux-$asset\\.tar\\.gz" &&
    assert_contains "$out" 'checksum\.sha256 = "[a-f0-9]{64}"' || return 1
  done
  [ "$(render dot_local/bin/symlink_nvim.tmpl "$LINUX")" = "../opt/nvim-$version/bin/nvim" ] ||
    { echo "  FAIL: Neovim release link"; return 1; }
  out="$(managed_for "$WIN")" && assert_not_contains "$out" '^\.local/bin/nvim$' || return 1
}

test_neovim() {
  local h="$TMP/nvimhome" out
  managed_for "$WIN" | grep -qx '.config/nvim/init.lua' && managed_for "$MAC" | grep -qx '.config/nvim/init.lua' || { echo "  FAIL: init.lua not managed everywhere"; return 1; }
  command -v nvim >/dev/null || { echo "  SKIP: no nvim"; return 0; }
  mkdir -p "$h/.config/nvim"; cp "$REPO/private_dot_config/nvim/init.lua" "$h/.config/nvim/init.lua"
  echo 'let g:local_order = "vim"' > "$h/.vimrc.local"
  echo 'vim.g.local_order = vim.g.local_order .. ":lua"' > "$h/.config/nvim/init.lua.local"
  out="$(env -u XDG_CONFIG_HOME -u XDG_STATE_HOME -u NVIM_APPNAME HOME="$h" COLORTERM=truecolor nvim --headless -i NONE \
    -c 'lua assert(vim.o.undofile and vim.o.smarttab and vim.o.termguicolors); assert(vim.g.local_order == "vim:lua"); assert(vim.fn.globpath(vim.o.runtimepath, "colors/habamax.*") == "" or vim.g.colors_name == "habamax"); assert(vim.o.clipboard:find("unnamed", 1, true) and vim.o.clipboard:find("unnamedplus", 1, true))' \
    -c 'if v:errmsg != "" | cquit | endif' -c 'qa!' </dev/null 2>&1)" ||
    { echo "  FAIL: Neovim errors: $out"; return 1; }
  out="$(env -u XDG_CONFIG_HOME -u XDG_STATE_HOME -u NVIM_APPNAME HOME="$h" COLORTERM= nvim --headless -i NONE \
    -c 'lua assert(not vim.o.termguicolors)' -c 'if v:errmsg != "" | cquit | endif' -c 'qa!' </dev/null 2>&1)" ||
    { echo "  FAIL: Neovim without truecolor: $out"; return 1; }
  [ -d "$h/.local/state/nvim/undo" ] || { echo "  FAIL: undo dir not created"; return 1; }
}

test_neovim_windows_loader() {    # Windows Neovim reads AppData/Local/nvim; the loader there runs the shared config
  local h="$TMP/nvimwin" out
  managed_for "$WIN" | grep -qx 'AppData/Local/nvim/init.lua' || { echo "  FAIL: loader not managed on Windows"; return 1; }
  assert_not_contains "$(managed_for "$MAC")" '^AppData' && assert_not_contains "$(managed_for "$LINUX")" '^AppData' || return 1
  command -v nvim >/dev/null || { echo "  SKIP: no nvim"; return 0; }
  mkdir -p "$h/.config/nvim" "$h/AppData/Local/nvim"
  cp "$REPO/AppData/Local/nvim/init.lua" "$h/AppData/Local/nvim/init.lua"
  echo 'vim.g.loaded_from = "shared"' > "$h/.config/nvim/init.lua"
  echo 'vim.g.loaded_from = vim.g.loaded_from .. ":local"' > "$h/.config/nvim/init.lua.local"
  out="$(env -u XDG_CONFIG_HOME -u NVIM_APPNAME HOME="$h" nvim --headless -i NONE -u "$h/AppData/Local/nvim/init.lua" \
    -c 'lua assert(vim.g.loaded_from == "shared:local")' -c 'if v:errmsg != "" | cquit | endif' -c 'qa!' </dev/null 2>&1)" ||
    { echo "  FAIL: loader: $out"; return 1; }
}

test_neovim_spider() {
  local h="$TMP/spiderhome" out p
  for p in "$MAC" "$LINUX" "$WIN"; do
    out="$(render .chezmoiexternal.toml.tmpl "$p")" || return 1
    assert_contains "$out" 'nvim-plugins/nvim-spider' &&
    assert_contains "$out" 'https://github\.com/chrisgrieser/nvim-spider\.git' || return 1
  done
  command -v nvim >/dev/null || { echo "  SKIP: no nvim"; return 0; }
  mkdir -p "$h/.config/nvim" "$h/.local/share/nvim-plugins/nvim-spider/lua"
  cp "$REPO/private_dot_config/nvim/init.lua" "$h/.config/nvim/init.lua"
  cat > "$h/.local/share/nvim-plugins/nvim-spider/lua/spider.lua" <<'LUA'
return {
  motion = function(key)
    vim.g.spider_motion = key
    vim.api.nvim_win_set_cursor(0, { 1, 2 })
  end,
}
LUA
  out="$(env -u XDG_CONFIG_HOME -u XDG_STATE_HOME -u NVIM_APPNAME HOME="$h" nvim --headless -i NONE \
    -c 'lua vim.api.nvim_buf_set_lines(0, 0, -1, false, {"myVariableName"}); vim.cmd("normal w"); assert(vim.g.spider_motion == "w"); assert(vim.api.nvim_win_get_cursor(0)[2] == 2); vim.cmd("normal 0dw"); assert(vim.api.nvim_get_current_line() == "VariableName"); for _, mode in ipairs({"n", "o", "x"}) do for _, key in ipairs({"w", "e", "b", "ge"}) do assert(vim.fn.maparg(key, mode) ~= "") end end' \
    -c 'if v:errmsg != "" | cquit | endif' -c 'qa!' </dev/null 2>&1)" ||
    { echo "  FAIL: nvim-spider mappings: $out"; return 1; }
}

test_neovim_surround_fzf() {
  local h="$TMP/pluginhome" out p
  for p in "$MAC" "$LINUX" "$WIN"; do
    out="$(render .chezmoiexternal.toml.tmpl "$p")" || return 1
    assert_contains "$out" 'https://github\.com/kylechui/nvim-surround\.git' &&
    assert_contains "$out" 'https://github\.com/ibhagwan/fzf-lua\.git' || return 1
  done
  command -v nvim >/dev/null || { echo "  SKIP: no nvim"; return 0; }
  mkdir -p "$h/.config/nvim" "$h/.local/share/nvim-plugins/nvim-surround/lua" "$h/.local/share/nvim-plugins/fzf-lua/lua"
  cp "$REPO/private_dot_config/nvim/init.lua" "$h/.config/nvim/init.lua"
  echo 'return { setup = function() vim.g.surround_loaded = true end }' > "$h/.local/share/nvim-plugins/nvim-surround/lua/nvim-surround.lua"
  echo 'return { files = function() vim.g.picker = "files" end, live_grep = function() vim.g.picker = "grep" end, buffers = function() vim.g.picker = "buffers" end }' > "$h/.local/share/nvim-plugins/fzf-lua/lua/fzf-lua.lua"
  out="$(env -u XDG_CONFIG_HOME -u XDG_STATE_HOME -u NVIM_APPNAME HOME="$h" nvim --headless -i NONE \
    -c 'lua assert(vim.g.surround_loaded); for _, pair in ipairs({{"ff", "files"}, {"fg", "grep"}, {"fb", "buffers"}}) do vim.api.nvim_feedkeys(" " .. pair[1], "xt", false); assert(vim.g.picker == pair[2]) end' \
    -c 'if v:errmsg != "" | cquit | endif' -c 'qa!' </dev/null 2>&1)" ||
    { echo "  FAIL: surround/fzf setup: $out"; return 1; }
}

test_neovim_lsp() {
  local h="$TMP/lsphome" out
  command -v nvim >/dev/null || { echo "  SKIP: no nvim"; return 0; }
  nvim --headless -u NONE -c 'if !has("nvim-0.11.3") | cquit | endif' -c 'qa!' >/dev/null 2>&1 ||
    { echo "  SKIP: Neovim older than 0.11.3"; return 0; }
  mkdir -p "$h/.config/nvim" "$h/.local/share/nvim-plugins/mason.nvim-v2/lua" "$h/.local/share/nvim-plugins/nvim-lspconfig-v2"
  cp "$REPO/private_dot_config/nvim/init.lua" "$h/.config/nvim/init.lua"
  echo 'return { setup = function() vim.g.mason_setup = true end }' > "$h/.local/share/nvim-plugins/mason.nvim-v2/lua/mason.lua"
  cat > "$h/.local/share/nvim-plugins/mason.nvim-v2/lua/mason-registry.lua" <<'LUA'
local M = {}
function M.is_installed(name) return name == "pyright" end
function M.refresh(callback) callback(true) end
function M.has_package() return true end
function M.get_package(name)
  local p = { callbacks = {} }
  function p:once(event, callback) self.callbacks[event] = callback end
  function p:install()
    vim.g["installed_" .. name] = true
    self.callbacks["install:success"]()
  end
  return p
end
return M
LUA
  out="$(env -u XDG_CONFIG_HOME -u XDG_STATE_HOME -u NVIM_APPNAME HOME="$h" nvim --headless -i NONE \
    --cmd 'lua vim.g.enabled_servers = {}; vim.lsp.enable = function(name, enabled) local t = vim.g.enabled_servers; t[#t + 1] = name .. ":" .. tostring(enabled); vim.g.enabled_servers = t end' \
    -c 'lua assert(vim.g.mason_setup); assert(vim.g["installed_csharp-language-server"] and vim.g["installed_rust-analyzer"]); assert(not vim.g.installed_pyright); vim.wait(200, function() return #vim.g.enabled_servers == 7 end); local s = table.concat(vim.g.enabled_servers, ","); for _, name in ipairs({"pyright", "csharp_ls", "rust_analyzer"}) do assert(s:find(name .. ":nil", 1, true)) end; assert(s:find("csharp_ls:false,csharp_ls:nil", 1, true)); assert(s:find("rust_analyzer:false,rust_analyzer:nil", 1, true)); vim.api.nvim_exec_autocmds("LspAttach", { buffer = 0, data = { client_id = 1 } }); for _, key in ipairs({"gd", "gr", "K", " rn", " ca"}) do assert(vim.fn.maparg(key, "n") ~= "") end' \
    -c 'if v:errmsg != "" | cquit | endif' -c 'qa!' </dev/null 2>&1)" ||
    { echo "  FAIL: language server setup: $out"; return 1; }
}

PS_PROFILE="private_dot_config/powershell/profile.ps1.tmpl"
PS_STUB="run_onchange_after_20-powershell-profile-stub.ps1.tmpl"

test_pwsh_profile() {
  local out
  out="$(render "$PS_PROFILE" "$WIN")" || { echo "  FAIL: render"; return 1; }
  printf '%s\n' "$out" > "$TMP/profile.ps1"
  pwsh_parses "$TMP/profile.ps1" || { echo "  FAIL: parse"; return 1; }
  assert_contains "$out" 'starship init powershell' && assert_contains "$out" 'STARSHIP_CONFIG = Join-Path \$HOME "\.config/starship\.toml"' && assert_not_contains "$out" 'oh-my-posh' &&
  assert_contains "$out" 'zoxide init powershell' && assert_contains "$out" "PSReadlineChordReverseHistory 'Ctrl\+r'" &&
  assert_contains "$out" "PSReadlineChordProvider 'Ctrl\+t'" && assert_contains "$out" 'local\.ps1' &&
  assert_contains "$out" 'function ggs \{ git status @args \}' &&
  assert_contains "$out" 'function ll \{ eza ' && assert_contains "$out" 'function ll \{ Get-ChildItem' &&
  assert_contains "$out" "EDITOR = 'nvim'" || return 1
  # Review Focus 4: identical on work and personal machines (OneDrive syncs this file)
  render "$PS_PROFILE" '{"os":"windows","work":true,"email":"w@x","name":"W"}' > "$TMP/p_work.ps1"
  render "$PS_PROFILE" '{"os":"windows","work":false,"email":"p@x","name":"P"}' > "$TMP/p_home.ps1"
  cmp -s "$TMP/p_work.ps1" "$TMP/p_home.ps1" || { echo "  FAIL: work/personal profiles differ"; return 1; }
  # Review Focus 1: loads with no tools installed and prints nothing to stderr
  out="$(env -i HOME="$TMP/pshome" PATH=/usr/bin:/bin "$(command -v pwsh)" -NoProfile -NonInteractive -Command ". '$TMP/profile.ps1'" 2>&1)"
  [ -z "$out" ] || { echo "  FAIL: bare profile output: $out"; return 1; }
  # only applied on Windows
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

INSTALL_SH="run_onchange_before_10-install-packages.sh.tmpl"
INSTALL_PS="run_onchange_before_10-install-packages.ps1.tmpl"
BACKUP_SH="run_once_before_00-backup.sh.tmpl"
BACKUP_PS="run_once_before_00-backup.ps1.tmpl"

test_install_scripts() {
  local out fb="$TMP/fakebin" h="$TMP/insthome"
  render "$INSTALL_SH" "$MAC" > "$TMP/i_mac.sh" && bash -n "$TMP/i_mac.sh" || { echo "  FAIL: mac script"; return 1; }
  assert_contains "$(cat "$TMP/i_mac.sh")" 'brew bundle' || return 1
  render "$INSTALL_SH" "$LINUX" > "$TMP/i_lin.sh" && bash -n "$TMP/i_lin.sh" || { echo "  FAIL: linux script"; return 1; }
  render "$INSTALL_PS" "$WIN" > "$TMP/i_win.ps1" && pwsh_parses "$TMP/i_win.ps1" || { echo "  FAIL: windows script"; return 1; }
  # Review Focus 5: every package manager fails -> script reports and exits 0
  mkdir -p "$fb" "$h"
  printf '#!/bin/sh\nexec "$@"\n' > "$fb/sudo"
  printf '#!/bin/sh\nexit 1\n' > "$fb/apt-get"; printf '#!/bin/sh\nexit 1\n' > "$fb/dpkg"; printf '#!/bin/sh\nexit 1\n' > "$fb/curl"
  printf '#!/bin/sh\necho chsh-called >&2\nexit 0\n' > "$fb/chsh"; chmod +x "$fb"/*
  out="$(env -i HOME="$h" SHELL=/bin/zsh PATH="$fb:/usr/bin:/bin" bash "$TMP/i_lin.sh" 2>&1)" || { echo "  FAIL: linux script exited non-zero: $out"; return 1; }
  assert_contains "$out" 'Failed:' && assert_contains "$out" 'apt-get install gh' && assert_contains "$out" 'starship' || return 1
  assert_not_contains "$out" 'chsh-called' || return 1           # already zsh -> no chsh
  out="$(env -i HOME="$h" SHELL=/bin/bash PATH="$fb:/usr/bin:/bin" bash "$TMP/i_lin.sh" 2>&1)"
  assert_contains "$out" 'chsh-called' || return 1               # bash -> chsh to zsh
  [ -s "$h/.local/state/dotfiles/install-failed" ] || { echo "  FAIL: no retry marker after a failure"; return 1; }
  render "$INSTALL_PS" '{"os":"windows","packages":{"psgallery":[]}}' > "$TMP/i_win2.ps1"
  out="$(env -i HOME="$h" PATH=/usr/bin:/bin "$(command -v pwsh)" -NoProfile -NonInteractive -File "$TMP/i_win2.ps1" 2>&1)" || { echo "  FAIL: windows script exited non-zero: $out"; return 1; }
  assert_contains "$out" 'Failed:.*winget' || return 1
  # winget: retry machine-wide only when there is no per-user installer, not after other failures
  cat > "$TMP/winget.ps1" <<'PS'
function winget {
    $line = "$args"
    if ($line -like 'list*') { $global:LASTEXITCODE = 1; return }
    Write-Output "CALL $line"
    if ($line -like '*Machine.Only*' -and $line -like '*--scope user*') { $global:LASTEXITCODE = -1978335216 }
    elseif ($line -like '*Broken.Pkg*') { $global:LASTEXITCODE = 5 }
    else { $global:LASTEXITCODE = 0 }
}
PS
  render "$INSTALL_PS" '{"os":"windows","packages":{"psgallery":[],"winget":["Machine.Only","Broken.Pkg"]}}' |
    sed '/^# Nerd Font/,/^if (-not (Install-Cask/d' >> "$TMP/winget.ps1"
  out="$("$(command -v pwsh)" -NoProfile -NonInteractive -File "$TMP/winget.ps1" 2>&1)" || { echo "  FAIL: winget script: $out"; return 1; }
  [ "$(grep -c 'CALL install --id Machine.Only' <<<"$out")" = 2 ] && [ "$(grep -c 'CALL install --id Broken.Pkg' <<<"$out")" = 1 ] ||
    { echo "  FAIL: winget retries: $out"; return 1; }
  assert_contains "$out" 'Failed: winget Broken\.Pkg$' || return 1
  # re-runs when the package list changes
  local h1 h2
  h1="$(render "$INSTALL_SH" "$MAC" | grep 'packages hash')"
  h2="$(render "$INSTALL_SH" '{"os":"darwin","packages":{"brew":["only-this"]}}' | grep 'packages hash')"
  [ -n "$h1" ] && [ "$h1" != "$h2" ] || { echo "  FAIL: hash does not track package list"; return 1; }
}

test_backup_scripts() {
  local h="$TMP/bkhome"; mkdir -p "$h"; echo "old zshrc" > "$h/.zshrc"; echo "[user]" > "$h/.gitconfig"
  mkdir -p "$h/.config/nvim"; echo 'vim.g.test = true' > "$h/.config/nvim/init.lua"
  render "$BACKUP_SH" "$MAC" > "$TMP/b.sh" && bash -n "$TMP/b.sh" || { echo "  FAIL: sh render"; return 1; }
  env -i HOME="$h" PATH=/usr/bin:/bin bash "$TMP/b.sh" >/dev/null || { echo "  FAIL: sh run"; return 1; }
  [ "$(cat "$h"/.dotfiles-backup/*/.zshrc)" = "old zshrc" ] && [ -f "$(echo "$h"/.dotfiles-backup/*/.gitconfig)" ] || { echo "  FAIL: sh backup missing"; return 1; }
  [ -f "$(echo "$h"/.dotfiles-backup/*/.config/nvim/init.lua)" ] || { echo "  FAIL: sh Neovim backup missing"; return 1; }
  [ ! -e "$(echo "$h"/.dotfiles-backup/*)/.tmux.conf" ] || { echo "  FAIL: backed up a file that didn't exist"; return 1; }
  render "$BACKUP_PS" "$WIN" > "$TMP/b.ps1" && pwsh_parses "$TMP/b.ps1" || { echo "  FAIL: ps1 render"; return 1; }
  local h2="$TMP/bkhome2"; mkdir -p "$h2"; echo "[user]" > "$h2/.gitconfig"
  env -i HOME="$h2" PATH=/usr/bin:/bin "$(command -v pwsh)" -NoProfile -NonInteractive -File "$TMP/b.ps1" >/dev/null || { echo "  FAIL: ps1 run"; return 1; }
  ls "$h2"/.dotfiles-backup/*/.gitconfig >/dev/null 2>&1 || { echo "  FAIL: ps1 backup missing"; return 1; }
}

# managed_for <platform-json> — what chezmoi would actually manage on that platform (one target per line).
managed_for() {
  chezmoi --source "$REPO" --config "$EMPTY_CFG" --config-format toml --destination "$TMP/nohome" \
    --override-data "$(jq -cn --argjson a "$DEFAULT_DATA" --argjson b "$1" '$a*$b')" managed --include all | grep -v '^\.oh-my-zsh/'
}

test_managed_per_os() {
  local m w l
  m="$(managed_for "$MAC")"; w="$(managed_for "$WIN")"; l="$(managed_for "$WSL")"
  for x in '^00-backup\.sh$' '^10-install-packages\.sh$' '^\.zshrc$' '^\.zshenv$' '^\.zprofile$' '^\.tmux\.conf$' '^\.oh-my-zsh$'; do
    assert_contains "$m" "$x" && assert_contains "$l" "$x" && assert_not_contains "$w" "$x" || return 1
  done
  for x in '^00-backup\.ps1$' '^10-install-packages\.ps1$' '^20-powershell-profile-stub\.ps1$' '^25-windows-terminal-font\.ps1$' '^\.config/powershell/profile\.ps1$'; do
    assert_contains "$w" "$x" && assert_not_contains "$m" "$x" && assert_not_contains "$l" "$x" || return 1
  done
  for x in '^05-ssh-config-local\.sh$'; do
    assert_contains "$m" "$x" && assert_contains "$l" "$x" && assert_not_contains "$w" "$x" || return 1
  done
  assert_contains "$w" '^05-ssh-config-local\.ps1$' && assert_not_contains "$m" '^05-ssh-config-local\.ps1$' || return 1
  assert_contains "$m" '^40-macos-defaults\.sh$' && assert_not_contains "$l" '40-macos' && assert_not_contains "$w" '40-macos' || return 1
  for x in '^\.gitconfig$' '^\.config/starship\.toml$' '^\.config/git/ignore$' '^\.ssh/config$'; do
    assert_contains "$m" "$x" && assert_contains "$l" "$x" && assert_contains "$w" "$x" || return 1
  done
}

# --- final review fixes ---
test_stub_safe_before_apply() {   # stub synced by OneDrive to a machine without profile.ps1 must not error
  local h="$TMP/stub2" pwsh prof out; pwsh="$(command -v pwsh)"; mkdir -p "$h"
  render "$PS_STUB" "$WIN" > "$TMP/stub2.ps1"
  env HOME="$h" "$pwsh" -NoProfile -NonInteractive -File "$TMP/stub2.ps1" >/dev/null || { echo "  FAIL: stub script"; return 1; }
  prof="$(env HOME="$h" "$pwsh" -NoProfile -Command '$PROFILE')"
  out="$(env HOME="$h" "$pwsh" -NoProfile -NonInteractive -Command ". '$prof'" 2>&1)"
  [ -z "$out" ] || { echo "  FAIL: stub without profile.ps1 printed: $out"; return 1; }
}

test_stub_empty_profile() {
  local h="$TMP/stub3" pwsh prof; pwsh="$(command -v pwsh)"; mkdir -p "$h"
  prof="$(env HOME="$h" "$pwsh" -NoProfile -Command '$PROFILE')"; mkdir -p "$(dirname "$prof")"; : > "$prof"
  render "$PS_STUB" "$WIN" > "$TMP/stub3.ps1"
  env HOME="$h" "$pwsh" -NoProfile -NonInteractive -File "$TMP/stub3.ps1" >/dev/null 2>&1 || { echo "  FAIL: stub script crashed on empty \$PROFILE"; return 1; }
  assert_contains "$(cat "$prof")" 'profile\.ps1'
}

test_lf_line_endings() {          # Git for Windows' default autocrlf=true must not turn scripts into CRLF
  local f
  for f in hooks/pre-commit dot_zshrc.tmpl tests/run.sh run_once_before_00-backup.sh.tmpl; do
    [ "$(git -C "$REPO" check-attr eol -- "$f" | awk '{print $NF}')" = "lf" ] || { echo "  FAIL: $f not eol=lf"; return 1; }
  done
}

test_font_failure_reported() {    # font not installed (here: not Windows) -> failure must be reported, not skipped
  local out
  render "$INSTALL_PS" '{"os":"windows","packages":{"psgallery":[]}}' > "$TMP/i_win3.ps1"
  out="$(env -i HOME="$TMP" PATH=/usr/bin:/bin "$(command -v pwsh)" -NoProfile -NonInteractive -File "$TMP/i_win3.ps1" 2>&1)"
  assert_contains "$out" 'Failed:.*CaskaydiaCove Nerd Font'
}

test_more_secrets_ignored() {     # chezmoi add of other credential files must be refused
  local src="$TMP/addsrc" h="$TMP/addhome" f
  git clone -q "$REPO" "$src"; cp "$REPO/.chezmoiignore" "$src/"   # test the working tree, not HEAD
  git -C "$src" add -A >/dev/null; git -C "$src" -c user.email=t@t -c user.name=t commit -qm wt --no-verify >/dev/null 2>&1
  mkdir -p "$h/.aws" "$h/.docker" "$h/.azure" "$h/.ssh/keys"
  local secrets=".aws/credentials .netrc .docker/config.json .npmrc .azure/accessTokens.json .ssh/id_ed25519 .ssh/known_hosts .ssh/keys/work"
  for f in $secrets; do echo secret > "$h/$f"; done
  for f in $secrets; do
    chezmoi --source "$src" --config "$EMPTY_CFG" --config-format toml --destination "$h" \
      --override-data "$(jq -cn --argjson a "$DEFAULT_DATA" --argjson b "$MAC" '$a*$b')" add "$h/$f" >/dev/null 2>&1
  done
  # sanity: a normal file IS added, so the test can tell "ignored" from "add broken"
  echo ok > "$h/.harmlessrc"
  chezmoi --source "$src" --config "$EMPTY_CFG" --config-format toml --destination "$h" \
    --override-data "$(jq -cn --argjson a "$DEFAULT_DATA" --argjson b "$MAC" '$a*$b')" add "$h/.harmlessrc" >/dev/null 2>&1
  [ -f "$src/dot_harmlessrc" ] || { echo "  FAIL: sanity add of harmless file did not work"; return 1; }
  rm -f "$src/dot_harmlessrc"
  [ -z "$(git -C "$src" status --porcelain)" ] || { echo "  FAIL: added: $(git -C "$src" status --porcelain | tr '\n' ' ')"; return 1; }
}

test_hook_auto_enabled() {        # every machine turns on the secrets hook, not just the Mac
  local clone="$TMP/hookclone" m w
  git clone -q "$REPO" "$clone"; cp -R "$REPO"/run_once_after_30-* "$clone/" 2>/dev/null
  chezmoi --source "$clone" --config "$EMPTY_CFG" --config-format toml execute-template \
    --override-data "$(jq -cn --argjson a "$DEFAULT_DATA" --argjson b "$MAC" '$a*$b')" < "$REPO/run_once_after_30-enable-secrets-hook.sh.tmpl" > "$TMP/h.sh" || { echo "  FAIL: render"; return 1; }
  bash "$TMP/h.sh" >/dev/null && [ "$(git -C "$clone" config core.hooksPath)" = "hooks" ] || { echo "  FAIL: sh did not set hooksPath"; return 1; }
  git -C "$clone" config --unset core.hooksPath
  chezmoi --source "$clone" --config "$EMPTY_CFG" --config-format toml execute-template \
    --override-data "$(jq -cn --argjson a "$DEFAULT_DATA" --argjson b "$WIN" '$a*$b')" < "$REPO/run_once_after_30-enable-secrets-hook.ps1.tmpl" > "$TMP/h.ps1" || { echo "  FAIL: ps render"; return 1; }
  "$(command -v pwsh)" -NoProfile -File "$TMP/h.ps1" >/dev/null && [ "$(git -C "$clone" config core.hooksPath)" = "hooks" ] || { echo "  FAIL: ps1 did not set hooksPath"; return 1; }
  m="$(managed_for "$MAC")"; w="$(managed_for "$WIN")"
  assert_contains "$m" '^30-enable-secrets-hook\.sh$' && assert_not_contains "$m" '^30-enable-secrets-hook\.ps1$' &&
  assert_contains "$w" '^30-enable-secrets-hook\.ps1$' && assert_not_contains "$w" '^30-enable-secrets-hook\.sh$'
}

test_hook_large_file() {          # secret near the top of a >64KB file must still be caught (no SIGPIPE false-negative)
  local r="$TMP/guard2" i
  git clone -q "$REPO" "$r"; cp -R "$REPO/hooks" "$r/"; git -C "$r" config core.hooksPath hooks
  git -C "$r" config user.email t@t; git -C "$r" config user.name t
  { echo "token = ghp_$(printf 'a%.0s' {1..36})"; for i in $(seq 1 20000); do echo "filler line $i xxxxxxxxxxxxxxxx"; done; } > "$r/dot_big"
  git -C "$r" add dot_big
  for i in 1 2 3 4 5; do
    if git -C "$r" commit -qm big >/dev/null 2>&1; then echo "  FAIL: large file with token committed (try $i)"; return 1; fi
  done
}

# ssh config: managed file includes config.local first; an existing hand-written config is moved there once
SSH_MIGRATE_SH="run_once_before_05-ssh-config-local.sh.tmpl"
SSH_MIGRATE_PS="run_once_before_05-ssh-config-local.ps1.tmpl"
test_ssh_config() {
  local out h="$TMP/sshhome" pwsh
  out="$(render private_dot_ssh/private_config.tmpl "$MAC")"
  [ "$(grep -v '^#' <<<"$out" | grep -v '^$' | head -1)" = "Include config.local" ] || { echo "  FAIL: Include not first"; return 1; }
  assert_contains "$out" 'UseKeychain yes' && assert_not_contains "$(render private_dot_ssh/private_config.tmpl "$LINUX")" 'UseKeychain' || return 1
  # Linux's OpenSSH rejects UseKeychain unless IgnoreUnknown covers it
  [ "$(grep -n IgnoreUnknown <<<"$out" | cut -d: -f1)" -lt "$(grep -n 'UseKeychain yes' <<<"$out" | cut -d: -f1)" ] || { echo "  FAIL: IgnoreUnknown must precede UseKeychain"; return 1; }
  printf '%s\n' "$out" > "$TMP/ssh_config"; ssh -G -F "$TMP/ssh_config" example.com >/dev/null 2>&1 || { echo "  FAIL: ssh rejects config"; return 1; }
  for f in "$SSH_MIGRATE_SH:bash" "$SSH_MIGRATE_PS:pwsh"; do
    local tmpl="${f%%:*}" sh="${f##*:}" script="$TMP/migrate.$([ "${f##*:}" = bash ] && echo sh || echo ps1)"
    [ "$sh" = pwsh ] && { pwsh="$(command -v pwsh)" || continue; sh="$pwsh -NoProfile -NonInteractive -File"; }
    render "$tmpl" "$MAC" > "$script"
    rm -rf "$h"; mkdir -p "$h/.ssh"; echo 'Host pi' > "$h/.ssh/config"
    env HOME="$h" $sh "$script" >/dev/null || { echo "  FAIL: $tmpl errored"; return 1; }
    [ ! -e "$h/.ssh/config" ] && [ "$(cat "$h/.ssh/config.local")" = "Host pi" ] || { echo "  FAIL: $tmpl did not move config"; return 1; }
    echo '# Managed by chezmoi' > "$h/.ssh/config"; env HOME="$h" $sh "$script" >/dev/null
    [ "$(cat "$h/.ssh/config.local")" = "Host pi" ] && [ ! -d "$h/.dotfiles-backup" ] || { echo "  FAIL: $tmpl touched a managed config"; return 1; }
    echo 'Host other' > "$h/.ssh/config"; env HOME="$h" $sh "$script" >/dev/null
    [ "$(cat "$h/.ssh/config.local")" = "Host pi" ] && [ "$(cat "$h"/.dotfiles-backup/*/ssh_config)" = "Host other" ] || { echo "  FAIL: $tmpl clobbered config.local"; return 1; }
    rm -rf "$h"; mkdir -p "$h"; env HOME="$h" $sh "$script" >/dev/null || { echo "  FAIL: $tmpl errored with no ~/.ssh"; return 1; }
  done
}

test_macos_defaults() {
  render run_onchange_after_40-macos-defaults.sh.tmpl "$MAC" > "$TMP/defaults.sh" && bash -n "$TMP/defaults.sh"
}

test_packages() {
  local d; d="$(chezmoi --source "$REPO" --config "$EMPTY_CFG" --config-format toml data --format json)" || { echo "  FAIL: data"; return 1; }
  for x in jq tree htop shellcheck eza git-delta; do
    jq -e --arg x "$x" '.packages.brew | index($x)' <<<"$d" >/dev/null && jq -e --arg x "$x" '.packages.apt | index($x)' <<<"$d" >/dev/null || { echo "  FAIL: $x missing"; return 1; }
  done
  jq -e '[.packages.script[].name] | index("zoxide") | not' <<<"$d" >/dev/null || { echo "  FAIL: zoxide still from script"; return 1; }
}

test_windows_terminal_font() {    # sets only the font, keeps everything else, backs up, safe to re-run
  local pwsh h="$TMP/wt" f s before out
  pwsh="$(command -v pwsh)"; s="$TMP/wt.ps1"
  f="$h/local/Packages/Microsoft.WindowsTerminal_8wekyb3d8bbwe/LocalState/settings.json"
  render run_onchange_after_25-windows-terminal-font.ps1.tmpl "$WIN" > "$s" && pwsh_parses "$s" || { echo "  FAIL: render"; return 1; }
  run_wt() { env HOME="$h" LOCALAPPDATA="$h/local" "$pwsh" -NoProfile -NonInteractive -File "$s" 2>&1; }
  mkdir -p "$h"
  out="$(run_wt)" || { echo "  FAIL: errored without Terminal: $out"; return 1; }
  assert_contains "$out" 'No Windows Terminal settings' && [ ! -e "$f" ] || return 1
  mkdir -p "$(dirname "$f")"
  cat > "$f" <<'JSON'
{
    // comment
    "copyOnSelect": false,
    "actions": [ { "id": "User.paste", "command": "paste" } ],
    "profiles": { "list": [
        { "name": "a", "font": { "face": "MesloLGM Nerd Font", "size": 11 } },
        { "name": "b", "font": { "face": "Consolas" } },
        { "name": "c", "fontFace": "MesloLGM Nerd Font" }
    ] }
}
JSON
  run_wt >/dev/null || { echo "  FAIL: script errored"; return 1; }
  jq -e '.profiles.defaults.font.face == "CaskaydiaCove Nerd Font" and .copyOnSelect == false
    and (.actions | type == "array" and length == 1)
    and .profiles.list[0].font == {"size": 11} and .profiles.list[1].font.face == "Consolas"
    and (.profiles.list[2] | has("fontFace") | not)' "$f" >/dev/null || { echo "  FAIL: result: $(cat "$f")"; return 1; }
  assert_contains "$(cat "$h"/.dotfiles-backup/*/windows-terminal-stable-settings.json)" '// comment' || return 1
  before="$(cat "$f")"; out="$(run_wt)"
  [ -z "$out" ] && [ "$(cat "$f")" = "$before" ] || { echo "  FAIL: second run not a no-op: $out"; return 1; }
  echo '{ broken' > "$f"; out="$(run_wt)" || { echo "  FAIL: errored on bad JSON"; return 1; }
  assert_contains "$out" 'Could not update' && [ "$(cat "$f")" = '{ broken' ]
}

GHOSTTY="private_dot_config/ghostty/config.ghostty.tmpl"
test_ghostty_config() {
  local on off intel
  on="$(render "$GHOSTTY" '{"os":"darwin","tmux_autostart":true,"chezmoi":{"arch":"arm64"}}')" || { echo "  FAIL: render"; return 1; }
  assert_contains "$on" '^font-family = CaskaydiaCove Nerd Font Mono$' &&
  assert_contains "$on" '^shell-integration-features = ssh-terminfo,ssh-env$' &&
  assert_contains "$on" '^command = /opt/homebrew/bin/tmux new-session -A -s main$' || return 1
  intel="$(render "$GHOSTTY" '{"os":"darwin","tmux_autostart":true,"chezmoi":{"arch":"amd64"}}')"
  assert_contains "$intel" '^command = /usr/local/bin/tmux new-session -A -s main$' || return 1
  off="$(render "$GHOSTTY" '{"os":"darwin","tmux_autostart":false}')"
  assert_not_contains "$off" '^command' || return 1
  assert_contains "$(managed_for "$MAC")" '^\.config/ghostty/config\.ghostty$' &&
  assert_not_contains "$(managed_for "$LINUX")" 'ghostty' && assert_not_contains "$(managed_for "$WIN")" 'ghostty'
}

# Ghostty also reads ~/Library/Application Support, which would override the managed file: move it aside once.
test_ghostty_migrate() {
  local h="$TMP/ghhome" d s="$TMP/ghmig.sh"
  d="$h/Library/Application Support/com.mitchellh.ghostty"
  render run_once_before_06-ghostty-config.sh.tmpl "$MAC" > "$s" && bash -n "$s" || { echo "  FAIL: render"; return 1; }
  mkdir -p "$d"; echo new > "$d/config.ghostty"; echo older > "$d/config.ghostty.bak"; echo legacy > "$d/config"
  env -i HOME="$h" PATH=/usr/bin:/bin bash "$s" >/dev/null || { echo "  FAIL: script errored"; return 1; }
  [ ! -e "$d/config.ghostty" ] && [ ! -e "$d/config.ghostty.bak" ] && [ ! -e "$d/config" ] || { echo "  FAIL: old config left behind"; return 1; }
  [ "$(cat "$h"/.dotfiles-backup/*/ghostty/config.ghostty)" = new ] && [ "$(cat "$h"/.dotfiles-backup/*/ghostty/config.ghostty.bak)" = older ] &&
  [ "$(cat "$h"/.dotfiles-backup/*/ghostty/config)" = legacy ] || { echo "  FAIL: backup missing"; return 1; }
  rm -rf "$h"; mkdir -p "$h"
  env -i HOME="$h" PATH=/usr/bin:/bin bash "$s" >/dev/null && [ ! -e "$h/.dotfiles-backup" ] || { echo "  FAIL: not a no-op without Ghostty"; return 1; }
}

# An app installed by hand must not make brew bundle fail; otherwise its cask is installed.
test_install_domain_account() {     # not in /etc/passwd: no chsh, hand over from ~/.bashrc once
  local fb="$TMP/dombin" h="$TMP/domhome" out i
  mkdir -p "$fb" "$h"
  render "$INSTALL_SH" "$LINUX" > "$TMP/i_dom.sh" || { echo "  FAIL: render"; return 1; }
  printf '#!/bin/sh\necho no.such.user\n' > "$fb/id"
  printf '#!/bin/sh\necho chsh-called\n' > "$fb/chsh"
  printf '#!/bin/sh\nexit 0\n' > "$fb/dpkg"; cp "$fb/dpkg" "$fb/sudo"; cp "$fb/dpkg" "$fb/apt-get"
  printf '#!/bin/sh\necho "zsh-started $*"\n' > "$fb/zsh"
  # fake installer that, like starship's, refuses bash
  printf '#!/bin/sh\nwhile [ "$1" != -o ]; do shift; done\necho "[ -z \\"\\$BASH_VERSION\\" ] || [ -n \\"\\$POSIXLY_CORRECT\\" ] || exit 1" > "$2"\n' > "$fb/curl"
  chmod +x "$fb"/*
  mkdir -p "$h/.local/state/dotfiles"; echo old > "$h/.local/state/dotfiles/install-failed"
  for i in 1 2; do out="$(env -i HOME="$h" SHELL=/bin/bash PATH="$fb:/usr/bin:/bin" bash "$TMP/i_dom.sh" 2>&1)"; done
  assert_not_contains "$out" 'chsh-called' && assert_contains "$out" 'All packages present' || return 1
  [ ! -e "$h/.local/state/dotfiles/install-failed" ] || { echo "  FAIL: marker kept after success"; return 1; }
  [ "$(grep -c 'dotfiles: start zsh' "$h/.bashrc")" = 1 ] || { echo "  FAIL: handover not added exactly once"; return 1; }
  out="$(env -i HOME="$h" PATH="$fb:/usr/bin:/bin" bash --rcfile "$h/.bashrc" -i </dev/null 2>&1)"
  assert_contains "$out" 'zsh-started' || return 1
  out="$(env -i HOME="$h" PATH="$fb:/usr/bin:/bin" DOTFILES_ZSH=1 bash --rcfile "$h/.bashrc" -i </dev/null 2>&1; env -i HOME="$h" PATH="$fb:/usr/bin:/bin" bash --rcfile "$h/.bashrc" -ic 'echo ran' 2>&1)"
  assert_not_contains "$out" 'zsh-started'
}

test_install_existing_app() {
  local fb="$TMP/brewbin" h="$TMP/brewhome" app="$TMP/Fake.app" out
  mkdir -p "$fb" "$h"
  printf '#!/bin/sh\ncase "$1" in list) exit ${BREW_HAS:-1};; bundle) for a in "$@"; do case "$a" in --file=*) cat "${a#--file=}";; esac; done;; esac\n' > "$fb/brew"; chmod +x "$fb/brew"
  render "$INSTALL_SH" "{\"os\":\"darwin\",\"packages\":{\"brew\":[\"jq\"],\"casks\":[],\"apps\":[{\"cask\":\"fakeapp\",\"path\":\"$app\"}]}}" > "$TMP/i_app.sh" || { echo "  FAIL: render"; return 1; }
  run_app() { env -i HOME="$h" PATH="$fb:/usr/bin:/bin" BREW_HAS="$1" bash "$TMP/i_app.sh" 2>&1; }
  out="$(run_app 1)"; assert_contains "$out" '^cask "fakeapp"$' || return 1       # not installed
  mkdir -p "$app"
  out="$(run_app 1)"; assert_not_contains "$out" '^cask "fakeapp"$' || return 1   # installed by hand
  out="$(run_app 0)"; assert_contains "$out" '^cask "fakeapp"$' || return 1       # installed by brew
  jq -e '.packages.apps | map(.cask) | index("ghostty")' <<<"$(chezmoi --source "$REPO" --config "$EMPTY_CFG" --config-format toml data --format json)" >/dev/null || { echo "  FAIL: ghostty not in package list"; return 1; }
}

# Claude Code: attribution turned off only where Claude is installed; other settings kept
CLAUDE_SH="run_onchange_after_35-claude-settings.sh.tmpl"
CLAUDE_PS="run_onchange_after_35-claude-settings.ps1.tmpl"

test_claude_settings() {
  local h="$TMP/claudehome" f out m w
  check() {   # check <settings-file>: attribution off, other keys kept
    jq -e '.attribution == {"commit":"","pr":"","sessionUrl":false} and .theme == "dark" and .statusLine.command == "bash ~/.claude/statusline.sh"' "$1" >/dev/null
  }
  check_plugins() {   # check_plugins <settings-file>: only the general .NET plugin on, unrelated plugins kept
    jq -e '.enabledPlugins["dotnet@dotnet-agent-skills"] == true and .enabledPlugins["other@x"] == true
      and ([.enabledPlugins | to_entries[] | select(.key | test("^dotnet.+@dotnet-agent-skills$")) | .value] == [range(13) | false])
      and .extraKnownMarketplaces["dotnet-agent-skills"].source.repo == "dotnet/skills"' "$1" >/dev/null
  }
  local plug='{"theme":"dark","enabledPlugins":{"other@x":true,"dotnet11@dotnet-agent-skills":true}}' macw winw
  macw="$(jq -c '.work=true' <<<"$MAC")"; winw="$(jq -c '.work=true' <<<"$WIN")"
  # bash: no Claude -> nothing created
  mkdir -p "$h"
  render "$CLAUDE_SH" "$MAC" > "$TMP/c.sh" || { echo "  FAIL: render"; return 1; }
  env -i HOME="$h" PATH=/usr/bin:/bin bash "$TMP/c.sh" >/dev/null || { echo "  FAIL: sh errored"; return 1; }
  [ ! -e "$h/.claude" ] || { echo "  FAIL: created ~/.claude without Claude installed"; return 1; }
  # bash: existing settings merged, other keys kept, backup made; second run is quiet
  mkdir -p "$h/.claude"; f="$h/.claude/settings.json"
  echo '{"theme":"dark","attribution":{"commit":"x"}}' > "$f"
  env -i HOME="$h" PATH=/usr/bin:/bin bash "$TMP/c.sh" >/dev/null || { echo "  FAIL: sh errored"; return 1; }
  check "$f" || { echo "  FAIL: sh result: $(cat "$f")"; return 1; }
  ls "$h"/.dotfiles-backup/*/claude-settings.json >/dev/null 2>&1 || { echo "  FAIL: no backup"; return 1; }
  out="$(env -i HOME="$h" PATH=/usr/bin:/bin bash "$TMP/c.sh")"; [ -z "$out" ] || { echo "  FAIL: rerun printed: $out"; return 1; }
  # bash: plugin choices on work machines only
  render "$CLAUDE_SH" "$macw" > "$TMP/cw.sh" || { echo "  FAIL: render work"; return 1; }
  echo "$plug" > "$f"; env -i HOME="$h" PATH=/usr/bin:/bin bash "$TMP/cw.sh" >/dev/null
  check "$f" && check_plugins "$f" || { echo "  FAIL: sh plugins: $(cat "$f")"; return 1; }
  render "$CLAUDE_SH" "$(jq -c '.work=false' <<<"$MAC")" > "$TMP/cp.sh"
  echo "$plug" > "$f"; env -i HOME="$h" PATH=/usr/bin:/bin bash "$TMP/cp.sh" >/dev/null
  jq -e --argjson p "$plug" '.enabledPlugins == $p.enabledPlugins and (has("extraKnownMarketplaces") | not)' "$f" >/dev/null ||
    { echo "  FAIL: plugins changed on a personal machine"; return 1; }
  # bash: invalid JSON left alone
  echo '{nope' > "$f"; env -i HOME="$h" PATH=/usr/bin:/bin bash "$TMP/c.sh" >/dev/null
  [ "$(cat "$f")" = '{nope' ] || { echo "  FAIL: invalid JSON overwritten"; return 1; }
  # ~/.claude/statusline.sh is applied only once Claude Code is there (claude on PATH or ~/.claude exists)
  local ch="$TMP/claudeabsent"; mkdir -p "$ch"   # PATH without claude; chezmoi by full path
  out="$(env HOME="$ch" PATH=/usr/bin:/bin "$(command -v chezmoi)" --source "$REPO" --config "$EMPTY_CFG" --config-format toml --destination "$ch" \
    --override-data "$(jq -cn --argjson a "$DEFAULT_DATA" --argjson b "$MAC" '$a*$b')" managed)"
  assert_not_contains "$out" '^\.claude' || return 1
  mkdir -p "$ch/.claude"
  out="$(env HOME="$ch" PATH=/usr/bin:/bin "$(command -v chezmoi)" --source "$REPO" --config "$EMPTY_CFG" --config-format toml --destination "$ch" \
    --override-data "$(jq -cn --argjson a "$DEFAULT_DATA" --argjson b "$MAC" '$a*$b')" managed)"
  assert_contains "$out" '^\.claude/statusline\.sh$' || return 1
  m="$(managed_for "$MAC")"; w="$(managed_for "$WIN")"
  assert_contains "$m" '^35-claude-settings\.sh$' && assert_not_contains "$m" '^35-claude-settings\.ps1$' &&
  assert_contains "$w" '^35-claude-settings\.ps1$' && assert_not_contains "$w" '^35-claude-settings\.sh$' || return 1
  # pwsh: same merge
  render "$CLAUDE_PS" "$WIN" > "$TMP/c.ps1" && pwsh_parses "$TMP/c.ps1" || { echo "  FAIL: ps1 parse"; return 1; }
  echo '{"theme":"dark","attribution":{"commit":"x"}}' > "$f"
  env HOME="$h" "$(command -v pwsh)" -NoProfile -NonInteractive -File "$TMP/c.ps1" >/dev/null || { echo "  FAIL: ps1 errored"; return 1; }
  check "$f" || { echo "  FAIL: ps1 result: $(cat "$f")"; return 1; }
  render "$CLAUDE_PS" "$winw" > "$TMP/cw.ps1" && pwsh_parses "$TMP/cw.ps1" || { echo "  FAIL: work ps1 parse"; return 1; }
  echo "$plug" > "$f"
  env HOME="$h" "$(command -v pwsh)" -NoProfile -NonInteractive -File "$TMP/cw.ps1" >/dev/null || { echo "  FAIL: work ps1 errored"; return 1; }
  check "$f" && check_plugins "$f" || { echo "  FAIL: ps1 plugins: $(cat "$f")"; return 1; }
}

# Copilot CLI: no Co-authored-by, quota in footer, only where Copilot is installed; other settings kept
COPILOT_SH="run_onchange_after_36-copilot-settings.sh.tmpl"
COPILOT_PS="run_onchange_after_36-copilot-settings.ps1.tmpl"

test_copilot_settings() {
  local h="$TMP/copilothome" f out m w ch="$TMP/copilotabsent"
  check() {   # check <settings-file>
    jq -e '.includeCoAuthoredBy == false and .footer == {"showQuota":true,"showBranch":false} and .theme == "dark"' "$1" >/dev/null
  }
  mkdir -p "$h"
  render "$COPILOT_SH" "$MAC" > "$TMP/cp.sh" || { echo "  FAIL: render"; return 1; }
  env -i HOME="$h" PATH=/usr/bin:/bin bash "$TMP/cp.sh" >/dev/null || { echo "  FAIL: sh errored"; return 1; }
  [ ! -e "$h/.copilot" ] || { echo "  FAIL: created ~/.copilot without Copilot installed"; return 1; }
  mkdir -p "$h/.copilot"; f="$h/.copilot/settings.json"
  echo '{"theme":"dark","includeCoAuthoredBy":true,"footer":{"showBranch":false}}' > "$f"
  env -i HOME="$h" PATH=/usr/bin:/bin bash "$TMP/cp.sh" >/dev/null || { echo "  FAIL: sh errored"; return 1; }
  check "$f" || { echo "  FAIL: sh result: $(cat "$f")"; return 1; }
  ls "$h"/.dotfiles-backup/*/copilot-settings.json >/dev/null 2>&1 || { echo "  FAIL: no backup"; return 1; }
  out="$(env -i HOME="$h" PATH=/usr/bin:/bin bash "$TMP/cp.sh")"; [ -z "$out" ] || { echo "  FAIL: rerun printed: $out"; return 1; }
  echo '{nope' > "$f"; env -i HOME="$h" PATH=/usr/bin:/bin bash "$TMP/cp.sh" >/dev/null
  [ "$(cat "$f")" = '{nope' ] || { echo "  FAIL: invalid JSON overwritten"; return 1; }
  # ~/.copilot/copilot-instructions.md is applied only once Copilot CLI is there
  mkdir -p "$ch"
  out="$(env HOME="$ch" PATH=/usr/bin:/bin "$(command -v chezmoi)" --source "$REPO" --config "$EMPTY_CFG" --config-format toml --destination "$ch" \
    --override-data "$(jq -cn --argjson a "$DEFAULT_DATA" --argjson b "$MAC" '$a*$b')" managed)"
  assert_contains "$out" '^\.gitconfig$' && assert_not_contains "$out" '^\.copilot' || return 1
  mkdir -p "$ch/.copilot"
  out="$(env HOME="$ch" PATH=/usr/bin:/bin "$(command -v chezmoi)" --source "$REPO" --config "$EMPTY_CFG" --config-format toml --destination "$ch" \
    --override-data "$(jq -cn --argjson a "$DEFAULT_DATA" --argjson b "$MAC" '$a*$b')" managed)"
  assert_contains "$out" '^\.copilot/copilot-instructions\.md$' || return 1
  m="$(managed_for "$MAC")"; w="$(managed_for "$WIN")"
  assert_contains "$m" '^36-copilot-settings\.sh$' && assert_not_contains "$m" '^36-copilot-settings\.ps1$' &&
  assert_contains "$w" '^36-copilot-settings\.ps1$' && assert_not_contains "$w" '^36-copilot-settings\.sh$' || return 1
  # pwsh: same merge
  render "$COPILOT_PS" "$WIN" > "$TMP/cp.ps1" && pwsh_parses "$TMP/cp.ps1" || { echo "  FAIL: ps1 parse"; return 1; }
  echo '{"theme":"dark","includeCoAuthoredBy":true,"footer":{"showBranch":false}}' > "$f"
  env HOME="$h" "$(command -v pwsh)" -NoProfile -NonInteractive -File "$TMP/cp.ps1" >/dev/null || { echo "  FAIL: ps1 errored"; return 1; }
  check "$f" || { echo "  FAIL: ps1 result: $(cat "$f")"; return 1; }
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
