# dotfiles

My shell, prompt, git, tmux and vim config for macOS, Linux, WSL and Windows (PowerShell 7), managed with [chezmoi](https://chezmoi.io).

- **vim**: plugin-free `.vimrc` (system clipboard, persistent undo, space as leader); git uses vim as its editor.
- **zsh** (macOS, Linux, WSL): oh-my-zsh, fzf, zoxide, starship; optional tmux autostart.
- **PowerShell 7** (Windows): starship, zoxide, PSFzf, same aliases.
- **Shared everywhere:** one starship prompt (`~/.config/starship.toml`), one alias list, one git config with per-OS settings, one global gitignore.
- **Key bindings:** Ctrl+R searches history, Ctrl+T picks a file, `z <dir>` jumps, `zi` picks a directory.

## Set up a new machine

The repo is private, so sign in to GitHub first. On first `init`, chezmoi asks for your name, whether this is a work machine, the matching email, and (macOS/Linux only) whether every new shell should start or attach a tmux session called `default` (skipped in VS Code terminals). Answers stay in the machine's local `~/.config/chezmoi/chezmoi.toml`.

### macOS

```sh
# Homebrew first: https://brew.sh
brew install gh chezmoi
gh auth login && gh auth setup-git
chezmoi init mclayton7
chezmoi diff            # review what will change
chezmoi apply -v
```

Then set the font in iTerm2: Settings → Profiles → Text → Font → **MesloLGM Nerd Font**.

### Linux / WSL (Debian or Ubuntu)

```sh
sudo apt update && sudo apt install -y gh git curl
sh -c "$(curl -fsLS get.chezmoi.io)" -- -b ~/.local/bin
gh auth login && gh auth setup-git
~/.local/bin/chezmoi init mclayton7
~/.local/bin/chezmoi diff
~/.local/bin/chezmoi apply -v       # asks for your password once to make zsh your login shell
```

On WSL, set the font in Windows Terminal instead (Settings → your Ubuntu profile → Appearance → Font face → MesloLGM Nerd Font).

### Windows (PowerShell 7)

```powershell
winget install Microsoft.PowerShell GitHub.cli twpayne.chezmoi Git.Git
# open a new PowerShell 7 (pwsh) window, then:
gh auth login; gh auth setup-git
chezmoi init mclayton7
chezmoi diff
chezmoi apply -v
```

Then set the font in Windows Terminal: Settings → PowerShell profile → Appearance → Font face → **MesloLGM Nerd Font**.

PowerShell 7 must be installed before `apply`: chezmoi runs the Windows scripts with `pwsh`.

### What `apply` does the first time

1. Backs up your existing `.zshrc`, `.zprofile`, `.gitconfig`, `.tmux.conf`, `.vimrc` (and on Windows, the PowerShell profile) to `~/.dotfiles-backup/<date>/`.
2. Installs the core tools, including starship and (on Windows) the Meslo Nerd Font for the current user: Homebrew on macOS, apt plus official installers on Linux and WSL, winget plus PSGallery on Windows. If something fails, for example because a work machine blocks it, the installer lists what failed and carries on.
3. Writes the config files.

### Work machines

If your company doesn't allow signing in to a personal GitHub account, make this repo public (it holds no secrets or company details) and run `chezmoi init https://github.com/mclayton7/dotfiles.git` without `gh auth`.

## Day-to-day

| Task | Command |
|---|---|
| Edit a file | `chezmoi edit ~/.zshrc` then `chezmoi apply` |
| See pending changes | `chezmoi diff` |
| Pull updates from GitHub and apply | `chezmoi update` |
| Commit and push changes | `chezmoi cd`, then `git commit -am "..." && git push` |

- **Add an alias:** edit `.chezmoidata/aliases.yaml`. Use `cmd:` for a command that's the same in both shells, or `zsh:`/`pwsh:` for shell-specific bodies.
- **Add a tool:** edit `.chezmoidata/packages.yaml`. The installer re-runs on the next `apply`.

## Machine-only config (never in this repo)

| File | Use for |
|---|---|
| `~/.zshrc.local` | zsh: company proxy, internal tools, one-off PATH entries |
| `~/.config/powershell/local.ps1` | the same for PowerShell |
| `~/.vimrc.local` | vim: extra settings or plugins for this machine only |
| `~/.gitconfig.local` | git: signing key, work-only settings (overrides the shared config) |

## Secrets

Keys, tokens and credential files (`.ssh`, `.gnupg`, `.kube`, `.aws`, `.azure`, `gh` auth, `.netrc`, `.npmrc` and others) never go in this repo. `.chezmoiignore` makes `chezmoi add` refuse them. A pre-commit hook (`hooks/pre-commit`) also blocks key files and token-like strings, and `chezmoi apply` turns that hook on automatically on every machine.

## Repo layout

- `dot_*`, `private_dot_config/`: config files (`.tmpl` = rendered per machine; `private_` keeps `~/.config` at mode 700)
- `.chezmoidata/`: shared alias and package lists
- `.chezmoitemplates/`: alias renderers for zsh and PowerShell
- `run_*`: backup, install, and PowerShell-profile scripts
- `tests/run.sh`: renders every platform's config on one machine and checks it (needs `jq`, `zsh`, `tmux`, `pwsh`, `python3`)
- `docs/`: design and build plan
