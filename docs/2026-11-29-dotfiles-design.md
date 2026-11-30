# Cross-platform dotfiles with chezmoi — design

Date: 2026-11-29 · Status: draft for approval

## Intent

One dotfiles repo that configures four kinds of machine — macOS, Linux, Linux under WSL, and Windows (PowerShell 7) — sharing as much config as possible, so every machine feels the same (same prompt, same aliases, same fzf/zoxide behavior) and a new machine is ready with one command.

## Goals

- One source of truth for shell, prompt, git, and tmux config across all four platforms.
- Per-OS differences expressed as small conditional sections inside shared files, not as duplicate copies.
- A new machine goes from nothing to configured with one command (`chezmoi init --apply <github-user>`), including installing the core tools.
- Re-running is safe: applying again changes nothing if nothing changed.
- The current Mac setup (oh-my-zsh, fzf/zoxide block, git config, tmux mouse mode) is migrated in without losing behavior.

## Non-goals

- Editor config (no nvim/VS Code settings for now; nvim isn't installed).
- fish shell config (only contains a Rancher Desktop PATH line; left unmanaged).
- macOS system defaults (`defaults write ...`), Windows registry tweaks.
- Terminal emulator config (iTerm2, Windows Terminal) — possible later.

## Anti-goals (failure even if it "works")

- Any secret (SSH/GPG keys, tokens, kube configs, `gh` auth) ending up in the repo.
- Breaking an existing shell so a new terminal won't open cleanly.
- Four drifting copies of the same file.
- Install steps that fail hard when a package is already present or a package manager is missing.

## Constraints

- Windows Documents folder is redirected into OneDrive (Known Folder Backup). The PowerShell profile lives at `$HOME\Documents\PowerShell\Microsoft.PowerShell_profile.ps1`, so it will also sync via OneDrive; that's acceptable. The chezmoi source repo must NOT live inside OneDrive (use chezmoi's default `~/.local/share/chezmoi`).
- Repo is private on GitHub, created with `gh` (already authenticated on the Mac).
- Machine-specific values (git name/email, work vs. personal) come from chezmoi's prompt on first init and are stored locally in `chezmoi.toml`, not hardcoded.
- Tools installed in third-party ways stay working: Rancher Desktop PATH block, Docker completions, iTerm2 shell integration (Mac only), `.dotnet/tools` PATH.

## Approaches considered

1. **chezmoi** — native on all four OSes, templates for per-OS sections, password-manager hooks for secrets, one-command bootstrap. Cost: learning its file naming (`dot_zshrc`) and `chezmoi edit`/`apply` workflow. **Chosen.**
2. Plain git repo + GNU stow + PowerShell install script — simplest mental model, but Windows symlinks need Developer Mode/admin, no templating means per-OS file copies and two install scripts.
3. Bare git repo in `$HOME` — no extra tool, but poor at per-OS differences and at Windows' different config locations.

## Decisions

### Prompt
Switch from starship (currently default config, no `starship.toml`, so nothing to migrate) to **oh-my-posh** everywhere, with one shared theme file at `~/.config/oh-my-posh/theme.omp.json` used by both zsh and PowerShell. Starting theme: a stock oh-my-posh theme copied into the repo so it's editable; exact theme left to the builder/user to tweak later.

### Shells
- **zsh** (macOS, Linux, WSL): one templated `.zshrc`. Keeps oh-my-zsh with `git` plugin (oh-my-zsh installed by chezmoi via `.chezmoiexternal` if missing). Sections: PATH, oh-my-zsh, completions, fzf, zoxide, oh-my-posh, aliases. Mac-only bits (Homebrew shellenv, iTerm2 integration, Rancher, dotnet tools, Docker completions) inside `{{ if eq .chezmoi.os "darwin" }}`. WSL detected via `.chezmoi.kernel.osrelease` containing `microsoft`; WSL extras: `clip.exe`-based clipboard alias, `open` → `explorer.exe`/`wslview`.
- `.zprofile` managed too (Homebrew shellenv on Mac; Linuxbrew if present).
- **PowerShell 7**: one profile that sets up oh-my-posh (same theme), zoxide, PSReadLine with fzf history (PSFzf module: Ctrl+R history, Ctrl+T files), and the shared aliases translated to PowerShell functions.
- **Shared aliases**: one list kept in a chezmoi data file and rendered into both zsh and PowerShell syntax, so adding an alias in one place reaches all shells.

### Other config
- `.gitconfig`: templated name/email; shared settings (`init.defaultBranch=main`, `push.autoSetupRemote`, LFS filter); per-OS `core.autocrlf` (`input` on Unix, `true` on Windows) and credential helper (osxkeychain / manager on Windows / `git-credential-manager.exe` from WSL if present).
- `~/.config/git/ignore`: migrated as-is.
- `.tmux.conf` (Unix only): current mouse setting plus clipboard integration per OS. Excluded on Windows via `.chezmoiignore`.

### Tool installation
chezmoi `run_onchange_` scripts install core tools with the native package manager and re-run only when the list changes:
- macOS: `brew bundle` from a Brewfile.
- Linux/WSL: `apt` (Debian/Ubuntu assumed); tools not packaged well on apt (oh-my-posh, zoxide, fzf if too old) via their official install scripts into `~/.local/bin`.
- Windows: `winget` (PowerShell script), plus `Install-Module PSFzf` from PSGallery.

Core tool list (user may trim): git, gh, fzf, zoxide, fd, bat, ripgrep, oh-my-posh, tmux (Unix), a Nerd Font (for oh-my-posh glyphs; Mac/Windows only — on WSL the font is set in Windows Terminal).

### Secrets
- Not stored in the repo at all for now. `.chezmoiignore` and a pre-commit check (git hook in the source repo) block `.ssh/`, `.gnupg/`, `.kube/`, `.config/gh/hosts.yml`, and files matching common key/token patterns.
- Password-manager integration is a later addition, not part of this build.

### Work vs. personal machines
The user has two work machines: one Windows and one WSL. On first `init`, chezmoi asks "Is this a work machine?" and stores the answer locally as `.work` (a boolean), alongside name and email.
- `.work` selects the git email (work email on work machines) and is available to every template for later differences.
- (My call) Each machine has unmanaged local override files for company-specific setup (proxy, certificates, internal tools): `~/.zshrc.local`, `~/.config/powershell/local.ps1`, and `~/.gitconfig.local` (pulled in with git's `[include]`). The shared files source these if present. Company specifics never enter the repo.
- (My call) Package installs are best-effort: if winget, apt or a single package fails (for example, blocked by company policy), the script reports it and continues instead of aborting `apply`.

### Bootstrap on a new machine (my call)
The repo is private, so a fresh machine authenticates first. Bootstrap is three steps, documented in the README:
1. Install `gh` and `chezmoi` (brew / apt + install script / winget).
2. `gh auth login` then `gh auth setup-git` (HTTPS, browser login; no SSH key needed).
3. `chezmoi init --apply <github-user>` (repo named `dotfiles`, chezmoi's default).

### zsh on Linux/WSL (my call)
The tool list includes zsh on Linux/WSL. The install script runs `chsh -s $(which zsh)` only if the login shell isn't already zsh (this prompts for the password once). bash config is not managed.

### Existing config on other machines (my call)
Before the first `apply` on each new machine, the README says to run `chezmoi diff`. A `run_once_before_` script copies any existing `.zshrc`, `.zprofile`, `.gitconfig`, `.tmux.conf` and PowerShell profile to `~/.dotfiles-backup/<date>/` before chezmoi overwrites them.

### PowerShell profile and OneDrive (my call)
The profile in OneDrive-synced Documents stays machine-neutral: identical output on every Windows machine, so OneDrive never has conflicting versions. Anything machine-specific goes in `~/.config/powershell/local.ps1` (outside OneDrive), which the profile dot-sources if present.

### Rollout order
1. Mac: create repo from current config, switch to oh-my-posh, verify a fresh terminal works. Back up current files first (`.zshrc.bak-*` already exists).
2. WSL / Linux: `chezmoi init --apply`, verify.
3. Windows: install chezmoi via winget, `init --apply`, verify PowerShell profile.

The Mac step is done by Claude now; the other machines are run by the user with the one-command bootstrap (instructions in the repo README).

## Left to the builder

- Exact repo file layout and chezmoi naming.
- Exact oh-my-posh stock theme picked as the starting point.
- How the alias data file is structured and rendered.
- README contents.
- Where this design doc ends up (proposed: `docs/` in the repo, excluded from apply via `.chezmoiignore`).
