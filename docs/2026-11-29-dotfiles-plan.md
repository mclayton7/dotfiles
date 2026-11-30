# Cross-platform chezmoi dotfiles Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A private `dotfiles` repo managed by chezmoi that configures macOS, Linux, WSL and Windows (PowerShell 7) from shared templates, applied and verified on the Mac.

**Architecture:** chezmoi source dir at `~/.local/share/chezmoi` (git repo, pushed to private GitHub `dotfiles`). Templates branch on two data values computed in `.chezmoi.toml.tmpl`: `.os` (`darwin|linux|windows`) and `.wsl` (bool), plus prompted `.name`, `.email`, `.work`. Because templates read `.os`/`.wsl` instead of `.chezmoi.os`, tests render every platform on the Mac with `chezmoi execute-template --override-data`.

**Tech Stack:** chezmoi, zsh + oh-my-zsh, oh-my-posh, fzf, zoxide, tmux, PowerShell 7 + PSReadLine + PSFzf, Homebrew / apt / winget, bash test script.

**Spec:** `docs/2026-11-29-dotfiles-design.md` (moved from `~/dotfiles-design.md` in Task 1)

## Global Constraints

- Source repo lives at `~/.local/share/chezmoi`, never inside OneDrive.
- GitHub repo: private, named `dotfiles`, created with `gh`.
- No secrets in the repo: `.ssh/`, `.gnupg/`, `.kube/`, `.config/gh/hosts.yml`, private keys, tokens.
- Name/email/work come from chezmoi prompts on init and live in local `chezmoi.toml` only.
- Unmanaged local override files, sourced if present: `~/.zshrc.local`, `~/.config/powershell/local.ps1`, `~/.gitconfig.local`.
- PowerShell profile output must be identical on every Windows machine (no `.work` / machine branches in it).
- Package installs are best-effort: a failing package manager or package is reported, never aborts `apply`.
- Keep on Mac: Rancher Desktop PATH (`~/.rd/bin`), Docker completions fpath, iTerm2 shell integration, `~/.dotnet/tools` PATH, `~/.local/bin` PATH, existing fzf/zoxide behavior.
- Starship is replaced by oh-my-posh using one theme file `~/.config/oh-my-posh/theme.omp.json`.

## Review Focus

1. A tool isn't installed yet (fresh machine, or install blocked at work): the shell must still open cleanly with no errors — every `eval`/`source` of fzf, zoxide, oh-my-posh, brew is guarded by `command -v`/`Test-Path`. Test in Task 4 (zsh with minimal PATH) and Task 6 (pwsh profile with tools absent).
2. Re-running `chezmoi apply` is a no-op: after apply, `chezmoi diff` is empty and run_onchange scripts don't re-run. Test in Task 8.
3. `chezmoi add ~/.ssh/id_ed25519` (or similar) must not reach a commit. Test in Task 1.
4. Work vs personal render of the PowerShell profile is byte-identical. Test in Task 6.
5. A package failure (apt/winget/brew) leaves the install script exiting 0 with a summary of failures. Test in Task 7.

---

## File Structure (source dir `~/.local/share/chezmoi`)

```
.chezmoi.toml.tmpl            # prompts + computed os/wsl data
.chezmoiignore                # docs/, tests/, README, per-OS exclusions
.chezmoiexternal.toml.tmpl    # oh-my-zsh (unix only)
.chezmoidata/aliases.yaml     # shared aliases
.chezmoidata/packages.yaml    # core tool list per package manager
.chezmoitemplates/aliases.zsh # renders aliases for zsh
.chezmoitemplates/aliases.ps1 # renders aliases for PowerShell
dot_gitconfig.tmpl
dot_config/git/ignore
dot_config/oh-my-posh/theme.omp.json
dot_zshrc.tmpl
dot_zprofile.tmpl
dot_tmux.conf.tmpl
Documents/PowerShell/Microsoft.PowerShell_profile.ps1.tmpl
run_once_before_00-backup.sh.tmpl
run_once_before_00-backup.ps1.tmpl
run_onchange_before_10-install-packages.sh.tmpl
run_onchange_before_10-install-packages.ps1.tmpl
hooks/pre-commit              # secrets guard (installed via core.hooksPath)
tests/run.sh                  # all tests; `tests/run.sh <name>` runs one
tests/lib.sh                  # render(), assert_contains(), assert_not_contains()
docs/2026-11-29-dotfiles-design.md
docs/2026-11-29-dotfiles-plan.md
README.md
```

Test helper interface (`tests/lib.sh`), used by every task:
- `render <source-file> '<override-json>'` → prints `chezmoi execute-template --override-data '<json>' < <file>`; default data `{"name":"Test User","email":"t@example.com","work":false}` merged under the override.
- `assert_contains <text> <pattern>` / `assert_not_contains <text> <pattern>` → grep -E; on failure print test name + pattern, return 1.
- Platforms: `MAC='{"os":"darwin","wsl":false}'`, `LINUX='{"os":"linux","wsl":false}'`, `WSL='{"os":"linux","wsl":true}'`, `WIN='{"os":"windows","wsl":false}'`.

---

### Task 1: Scaffold repo, config data, ignore rules, secrets guard

**Files:**
- Create: `.chezmoi.toml.tmpl`, `.chezmoiignore`, `hooks/pre-commit`, `tests/lib.sh`, `tests/run.sh`, `README.md` (bootstrap stub)
- Move: `~/dotfiles-design.md` → `docs/2026-11-29-dotfiles-design.md`, `~/dotfiles-plan.md` → `docs/2026-11-29-dotfiles-plan.md`

**Interfaces:**
- Produces: data keys `.name` (string), `.email` (string, chosen from prompted `email_personal`/`email_work` by `.work`), `.work` (bool), `.os` (string), `.wsl` (bool); helpers in `tests/lib.sh`.

- [ ] **Step 1:** `brew install chezmoi powershell` (pwsh is needed on the Mac to parse-test the PowerShell templates); `chezmoi init` (creates empty source dir with git); `git -C ~/.local/share/chezmoi config core.hooksPath hooks`.
- [ ] **Step 2: Write failing tests** `test_config_data` and `test_secrets_guard` in `tests/run.sh`:
  - `test_config_data`: `chezmoi execute-template --init --promptString name=A,email_personal=p@x,email_work=w@x --promptBool work=true < .chezmoi.toml.tmpl` contains `email = "w@x"`, `work = true`, `os = "darwin"`, `wsl = false`; with `work=false` contains `email = "p@x"`.
  - `test_secrets_guard`: in a temp clone, stage `private_dot_ssh/private_id_ed25519` containing `-----BEGIN OPENSSH PRIVATE KEY-----` → `git commit` exits non-zero; stage `dot_config/gh/hosts.yml` → non-zero; stage `dot_gitconfig.tmpl` → exits 0.
  - `.chezmoiignore` test: `chezmoi managed` lists none of `docs`, `tests`, `README.md`, `hooks`.
- [ ] **Step 3:** Run `tests/run.sh config_data secrets_guard` → FAIL.
- [ ] **Step 4:** Implement. `.chezmoi.toml.tmpl` uses `promptStringOnce`/`promptBoolOnce`; `wsl` = `.chezmoi.kernel.osrelease | lower | contains "microsoft"` guarded for non-linux. `hooks/pre-commit` (bash) rejects staged paths matching `(^|/)(private_)?dot_(ssh|gnupg|kube)/|gh/hosts\.yml|\.pem$|id_(rsa|ed25519|ecdsa)` and staged content matching `BEGIN [A-Z ]*PRIVATE KEY|ghp_[A-Za-z0-9]{36}|gho_[A-Za-z0-9]{36}|AKIA[0-9A-Z]{16}`. `.chezmoiignore`: `docs/ tests/ hooks/ README.md`; also ignore `.ssh .gnupg .kube .config/gh` targets entirely.
- [ ] **Step 5:** Run tests → PASS.
- [ ] **Step 6:** Commit; `gh repo create dotfiles --private --source ~/.local/share/chezmoi --push`.

### Task 2: Git config

**Files:** Create `dot_gitconfig.tmpl`, `dot_config/git/ignore` (copied from current `~/.config/git/ignore`).

**Interfaces:** Consumes `.name .email .os .wsl`.

- [ ] **Step 1: Failing test** `test_gitconfig`: for each platform render and write to temp file; `git config -f <file> --list` succeeds; `user.email` = data email; `init.defaultbranch=main`; `push.autosetupremote=true`; `filter.lfs.required=true`; `include.path=~/.gitconfig.local`. `core.autocrlf`: `input` for MAC/LINUX/WSL, `true` for WIN. `credential.helper`: `osxkeychain` (MAC), `manager` (WIN), on WSL `/mnt/c/Program Files/Git/mingw64/bin/git-credential-manager.exe`, LINUX none. With `{"work":true,"email":"w@x"}` → `user.email=w@x`.
- [ ] **Step 2:** Run → FAIL. **Step 3:** Implement (include block last so local overrides win). **Step 4:** Run → PASS. **Step 5:** Commit.

### Task 3: Shared aliases

**Files:** Create `.chezmoidata/aliases.yaml`, `.chezmoitemplates/aliases.zsh`, `.chezmoitemplates/aliases.ps1`.

**Interfaces:** Produces template names `aliases.zsh`, `aliases.ps1` (included with `{{ template "aliases.zsh" . }}`). Data shape:
```yaml
aliases:
  - { name: gs, cmd: "git status" }
  - { name: ll, cmd: "ls -la", unix_only: true }
```
Starting list: `gs`, `gd` (git diff), `gl` (git log --oneline --graph -20), `..` (cd ..), `ll` (unix_only). Keep short; user extends.

- [ ] **Step 1: Failing test** `test_aliases`: zsh render contains `alias gs='git status'` and `alias ll='ls -la'`, passes `zsh -n`; ps1 render contains `function gs { git status @args }`, does not contain `ll`, parses with `pwsh -NoProfile -Command "[System.Management.Automation.Language.Parser]::ParseInput(...)"` with zero errors. PowerShell names that collide with built-in aliases (`gl`, `gs`? check `Get-Alias`) are preceded by `Remove-Item Alias:<name> -Force -ErrorAction SilentlyContinue`.
- [ ] **Step 2–5:** Run → FAIL, implement, PASS, commit.

### Task 4: zsh, oh-my-zsh, oh-my-posh theme

**Files:** Create `dot_zshrc.tmpl`, `dot_zprofile.tmpl`, `.chezmoiexternal.toml.tmpl`, `dot_config/oh-my-posh/theme.omp.json` (copy of stock `jandedobbeleer.omp.json` from oh-my-posh's themes).

**Interfaces:** Consumes `.os .wsl`, template `aliases.zsh`.

Section order in `.zshrc`: PATH (`~/.local/bin`; MAC adds `~/.rd/bin`, `~/.dotnet/tools`) → oh-my-zsh (`ZSH=$HOME/.oh-my-zsh`, `plugins=(git)`, `ZSH_THEME=""`) → MAC: Docker fpath + iTerm2 integration → `compinit` → fzf env vars exactly as in the current `~/.zshrc` + `source <(fzf --zsh)` → zoxide → oh-my-posh (`eval "$(oh-my-posh init zsh --config ~/.config/oh-my-posh/theme.omp.json)"`) → WSL: `alias pbcopy='clip.exe'`, `alias open='explorer.exe'` → aliases → `[ -f ~/.zshrc.local ] && source ~/.zshrc.local`. `.zprofile`: brew shellenv for `/opt/homebrew/bin/brew` (MAC) or `/home/linuxbrew/.linuxbrew/bin/brew` (LINUX, if present). External: oh-my-zsh as `archive` from GitHub master tarball, `refreshPeriod = "168h"`, unix only.

- [ ] **Step 1: Failing test** `test_zshrc`:
  - MAC, LINUX, WSL renders pass `zsh -n`.
  - MAC contains `.rd/bin`, `iterm2_shell_integration`, `docker/completions`; LINUX and WSL contain none of these.
  - WSL contains `clip.exe`; LINUX and MAC don't.
  - All contain `oh-my-posh init zsh --config`, `zoxide init zsh`, `fzf --zsh`, `.zshrc.local`; none contain `starship`.
  - Review Focus 1: write MAC render to a temp `ZDOTDIR/.zshrc`, run `env -i HOME=$tmp PATH=/usr/bin:/bin ZDOTDIR=$tmp zsh -i -c 'echo ok' 2>&1` → output is exactly `ok` (no "command not found").
  - `.chezmoiexternal` render for WIN is empty; for MAC contains `.oh-my-zsh`.
- [ ] **Step 2–5:** Run → FAIL, implement, PASS, commit.

### Task 5: tmux

**Files:** Create `dot_tmux.conf.tmpl`; add `.tmux.conf` to `.chezmoiignore` when `.os == "windows"`.

Content: `set -g mouse on` (existing), `set -g set-clipboard on`, copy-mode `y` pipes to `pbcopy` (MAC), `clip.exe` (WSL), `xclip -selection clipboard` (LINUX, only if present via `if-shell`).

- [ ] **Step 1: Failing test** `test_tmux`: each unix render loads with `tmux -L test -f <file> start-server \; kill-server` exit 0; MAC contains `pbcopy`, WSL contains `clip.exe`; WIN rendering of `.chezmoiignore` contains `.tmux.conf`.
- [ ] **Step 2–5:** Run → FAIL, implement, PASS, commit.

### Task 6: PowerShell profile

**Files:** Create `Documents/PowerShell/Microsoft.PowerShell_profile.ps1.tmpl`; `.chezmoiignore` ignores `Documents` when `.os != "windows"`.

**Interfaces:** Consumes template `aliases.ps1`. Must NOT reference `.work`, `.email`, `.name`.

Content: oh-my-posh init with `$HOME/.config/oh-my-posh/theme.omp.json`; zoxide (`Invoke-Expression (& { (zoxide init powershell | Out-String) })`); PSReadLine (`PredictionSource History`); PSFzf with `Set-PsFzfOption -PSReadlineChordProvider 'Ctrl+t' -PSReadlineChordReverseHistory 'Ctrl+r'`; aliases; dot-source `$HOME/.config/powershell/local.ps1` if present. Each tool block guarded by `Get-Command ... -ErrorAction SilentlyContinue` / `Get-Module -ListAvailable PSFzf`.

- [ ] **Step 1: Failing test** `test_pwsh_profile`:
  - WIN render parses with zero errors in pwsh.
  - Review Focus 4: render with `{"os":"windows","work":true,"email":"w@x"}` and `{"os":"windows","work":false,"email":"p@x"}` → `cmp` identical.
  - Review Focus 1: `pwsh -NoProfile -Command ". <rendered file>"` with `PATH=/usr/bin:/bin` (no oh-my-posh/zoxide/fzf) produces no error output.
  - WIN `.chezmoiignore` render doesn't contain `Documents`; MAC does.
- [ ] **Step 2–5:** Run → FAIL, implement, PASS, commit.

### Task 7: Backup and package install scripts

**Files:** Create `.chezmoidata/packages.yaml`, `run_once_before_00-backup.sh.tmpl`, `run_once_before_00-backup.ps1.tmpl`, `run_onchange_before_10-install-packages.sh.tmpl`, `run_onchange_before_10-install-packages.ps1.tmpl`. `.chezmoiignore`: `.sh` scripts on windows, `.ps1` scripts on non-windows (`.chezmoiignore` must list the script names).

packages.yaml:
```yaml
packages:
  brew:   [git, gh, fzf, zoxide, fd, bat, ripgrep, tmux, jandedobbeleer/oh-my-posh/oh-my-posh, chezmoi]
  casks:  [font-meslo-lg-nerd-font, powershell]
  apt:    [git, zsh, fzf, fd-find, bat, ripgrep, tmux, curl, unzip]
  script: [oh-my-posh, zoxide]   # installed via official install scripts into ~/.local/bin on linux
  winget: [Git.Git, GitHub.cli, junegunn.fzf, ajeetdsouza.zoxide, sharkdp.fd, sharkdp.bat, BurntSushi.ripgrep.MSVC, JanDeDobbeleer.OhMyPosh, Microsoft.PowerShell, twpayne.chezmoi]
  psgallery: [PSFzf]
```
Linux script: also `ln -sf $(command -v fdfind) ~/.local/bin/fd` and `batcat` → `bat` when Debian names are used; `chsh -s "$(command -v zsh)"` only if `$SHELL` isn't zsh. Each install runs in a function that records failures in an array; script ends with `echo "Failed: ..."` and `exit 0`. Script includes `# packages hash: {{ .packages | toJson | sha256sum }}` so it re-runs when the list changes. Backup scripts copy existing `.zshrc .zprofile .gitconfig .tmux.conf` / PowerShell profile to `~/.dotfiles-backup/<YYYYMMDD-HHMMSS>/` if they exist and aren't already chezmoi-managed output.

- [ ] **Step 1: Failing test** `test_install_scripts`:
  - MAC and LINUX renders pass `bash -n`; WIN `.ps1` render parses in pwsh.
  - Review Focus 5: run LINUX render with `PATH=$fakebin:/usr/bin:/bin`, where `$fakebin` has `sudo` (runs its args), `apt-get` (exit 1), `curl` (exit 1), `chsh` (exit 0) and `SHELL=/bin/zsh` → exits 0, output contains `Failed:`.
  - Changing a package in a temp copy of packages.yaml changes the rendered hash line.
  - Backup: run MAC backup render with `HOME=$tmp` containing a `.zshrc` → `$tmp/.dotfiles-backup/*/.zshrc` exists.
- [ ] **Step 2–5:** Run → FAIL, implement, PASS, commit.

### Task 8: Apply on the Mac, README, push

**Files:** Modify `README.md`.

- [ ] **Step 1:** `tests/run.sh` → all PASS.
- [ ] **Step 2:** `chezmoi init` (answers prompts: name `Mac Clayton`, personal email from current `.gitconfig`, work `false`); `chezmoi diff` → review: only expected changes to `.zshrc`, `.zprofile`, `.gitconfig`, `.tmux.conf`, new theme + oh-my-zsh refresh.
- [ ] **Step 3:** `chezmoi apply -v`. Install script runs `brew bundle`.
- [ ] **Step 4: Verify** (Review Focus 2 + behavior):
  - `chezmoi diff` → empty; second `chezmoi apply -v` → no scripts run.
  - `zsh -ic 'command -v oh-my-posh && type z zi && bindkey "^R" && echo $PATH' ` shows oh-my-posh path, z/zi functions, `fzf-history-widget`, PATH includes `.rd/bin`, `.dotnet/tools`, `.local/bin`.
  - `git config user.email` = personal email; `git config core.autocrlf` = `input`.
  - `ls ~/.dotfiles-backup/*/.zshrc` exists.
  - User opens a new iTerm2 tab and confirms the prompt renders (Nerd Font set in iTerm2: Settings → Profiles → Text → MesloLGM Nerd Font).
- [ ] **Step 5:** README: what this is; bootstrap per OS (install gh + chezmoi → `gh auth login` + `gh auth setup-git` → `chezmoi init --apply <github-user>`); run `chezmoi diff` before first apply; local override files; how to add an alias/package; work-machine note (public-repo fallback if personal GitHub is disallowed). Commit, push.
