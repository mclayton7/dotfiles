# dotfiles

My shell, prompt, git, ssh, tmux (and psmux on Windows) and Neovim config for macOS, Linux, WSL and Windows (PowerShell 7), managed with [chezmoi](https://chezmoi.io).

- **Neovim**: Lua config (system clipboard, persistent undo, space as leader); nvim-spider moves through camelCase and snake_case, nvim-surround edits surrounding quotes and brackets, and fzf-lua finds files (`<leader>ff`), searches text (`<leader>fg`), and switches buffers (`<leader>fb`). fzf-lua requires fzf > 0.36. Mason automatically installs Pyright, csharp-ls, and rust-analyzer for LSP support; installation requires Node.js/npm and the .NET SDK, and Rust projects need a Rust toolchain. Use `:Mason` to check installation and `:MasonLog` to diagnose failures. Git uses Neovim as its editor. On Windows, a small `AppData\Local\nvim\init.lua` loads the shared config from `~/.config/nvim`.
- **Ghostty** (macOS): CaskaydiaCove Nerd Font, ssh integration, and (if you chose tmux autostart) opens straight into tmux.
- **zsh** (macOS, Linux, WSL): oh-my-zsh, fzf, zoxide, starship, autosuggestions and syntax highlighting; optional tmux autostart.
- **git**: delta for diffs (when installed), `pull --ff-only`, prune on fetch, rerere, zdiff3 conflicts (needs git 2.35+), gh for GitHub HTTPS auth on every OS.
- **tmux**: no Esc delay, truecolor, windows numbered from 1, splits open in the current directory.
- **ssh**: a shared `~/.ssh/config` (agent, keychain on macOS, keep-alives) that includes your machine's `~/.ssh/config.local` first. Keys are never managed.
- **macOS**: fast key repeat, Finder shows hidden files, extensions and the path bar, no `.DS_Store` on network or USB drives.
- **PowerShell 7** (Windows): starship, zoxide, PSFzf, same aliases.
- **Claude Code** (only where it's installed): no `Co-Authored-By`/"Generated with Claude Code" attribution in commits and PRs, and a shared status line (`~/.claude/statusline.sh`: model, folder, branch, context use, 5-hour and weekly limits; needs jq, and Git Bash on Windows). On work machines, also the `dotnet/skills` plugins, with only the general `dotnet` one turned on.
- **GitHub Copilot CLI** (only where it's installed): no `Co-authored-by: Copilot` trailer, plan usage (quota) in the footer, and `~/.copilot/copilot-instructions.md` telling it not to mention Copilot in commit messages.
- **Shared everywhere:** one starship prompt with an OS icon and per-platform colours (`~/.config/starship.toml`), one alias list, one git config with per-OS settings, one global gitignore.
- **Key bindings:** Ctrl+R searches history, Ctrl+T picks a file, `z <dir>` jumps, `zi` picks a directory.

## Set up a new machine

The repo is private, so sign in to GitHub first. On first `init`, chezmoi asks for your name, whether this is a work machine, the matching email, and (macOS/Linux only) whether every new shell should start or attach a tmux session called `main` (skipped in VS Code terminals). Answers stay in the machine's local `~/.config/chezmoi/chezmoi.toml`.

### macOS

```sh
# Homebrew first: https://brew.sh
brew install gh chezmoi
gh auth login && gh auth setup-git
chezmoi init mclayton7
chezmoi diff            # review what will change
chezmoi apply -v
```

Then open Ghostty: `apply` installs it (unless you already have) and configures the font. If you also use iTerm2, set its font in Settings → Profiles → Text → Font → **CaskaydiaCove Nerd Font**.

### Linux / WSL (Debian or Ubuntu)

```sh
sudo apt update && sudo apt install -y gh git curl
sh -c "$(curl -fsLS get.chezmoi.io)" -- -b ~/.local/bin
gh auth login && gh auth setup-git
~/.local/bin/chezmoi init mclayton7
~/.local/bin/chezmoi diff
~/.local/bin/chezmoi apply -v       # asks for your password once to make zsh your login shell
```

On WSL, the font comes from Windows Terminal on the Windows side. Run the [Windows setup](#windows-powershell-7) too and it's installed and selected for you. To do it by hand, install [CaskaydiaCove Nerd Font](https://www.nerdfonts.com/font-downloads) on Windows, then Settings → Defaults → Appearance → Font face → **CaskaydiaCove Nerd Font**.

On x86-64 and ARM64 Linux, `apply` installs the official Neovim release into `~/.local/opt` and links it in `~/.local/bin`; the distro package is left untouched. The release and checksums are pinned in `.chezmoidata/neovim.yaml`.

### Windows (PowerShell 7)

```powershell
winget install Microsoft.PowerShell GitHub.cli twpayne.chezmoi Git.Git
# open a new PowerShell 7 (pwsh) window, then:
gh auth login; gh auth setup-git
chezmoi init mclayton7
chezmoi diff
chezmoi apply -v
```

`apply` installs **CaskaydiaCove Nerd Font** and makes it the Windows Terminal default for every profile, including WSL ones. Restart Windows Terminal afterwards. A profile where you chose a different non-Meslo font keeps it.

PowerShell 7 must be installed before `apply`: chezmoi runs the Windows scripts with `pwsh`.

### What `apply` does the first time

1. Moves an existing hand-written `~/.ssh/config` to `~/.ssh/config.local` (your hosts keep working; the managed config includes it).
2. Backs up your existing `.zshrc`, `.zshenv`, `.zprofile`, `.gitconfig`, `.tmux.conf`, `.config/nvim` (and on Windows, `AppData\Local\nvim`, the PowerShell profile and, if changed, Windows Terminal's `settings.json`) to `~/.dotfiles-backup/<date>/`. On macOS, any Ghostty config in `~/Library/Application Support/com.mitchellh.ghostty/` is moved there too, so it can't override the managed one.
3. Installs the core tools (git, gh, glab, fzf, zoxide, fd, bat, ripgrep, jq, delta, eza, shellcheck, tldr, tree, htop and more), including starship and CaskaydiaCove Nerd Font (on macOS and Windows) and psmux (Windows): Homebrew on macOS, apt plus official installers on Linux and WSL, winget plus PSGallery on Windows. If something fails, for example because a work machine blocks it, the installer lists what failed, carries on, and tries again on the next `apply`. For domain accounts, where `chsh` doesn't work, it starts zsh from `~/.bashrc` instead. On Ubuntu 22.04, `git-delta`, `eza` and `glab` aren't in apt and are reported as failed; everything still works without them.
4. Writes the config files. On Windows, sets the Windows Terminal font (only the font: the rest of `settings.json` is kept, though any comments in it are dropped).
5. On macOS, applies the `defaults` above (log out and back in for key repeat).
6. If Claude Code is installed (`claude` on PATH or `~/.claude` exists), sets `attribution`, `statusLine`, `outputStyle` and, on work machines, the .NET plugin choices in `~/.claude/settings.json`, keeping everything else in it (backup in `~/.dotfiles-backup/`). Install Claude Code later and the next `apply` does it.
7. If Copilot CLI is installed (`copilot` on PATH or `~/.copilot` exists), sets `includeCoAuthoredBy: false` and `footer.showQuota: true` in `~/.copilot/settings.json` the same way.

### Work machines

If your company doesn't allow signing in to a personal GitHub account, make this repo public (it holds no secrets or company details) and run `chezmoi init https://github.com/mclayton7/dotfiles.git` without `gh auth`.

### Self-hosted GitLab

`chezmoi init` asks for optional self-hosted GitLab hosts (hostnames only, no `https://`, separated by spaces or commas). They are stored only in the local `chezmoi.toml`. Git over HTTPS to those hosts uses `glab`'s token: on each host, create a token with the `api` and `write_repository` scopes, then run `glab auth login --hostname <host>`. On a machine that was set up earlier, run `chezmoi init` and then `chezmoi apply` to be asked. To change the list later, edit `gitlab_hosts` in `chezmoi.toml` and run `chezmoi apply`.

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
| `~/.vimrc.local` | Vimscript settings shared with Neovim, loaded before its Lua overrides |
| `~/.config/nvim/init.lua.local` | Neovim: extra Lua settings or plugins for this machine only |
| `~/.gitconfig.local` | git: signing key, work-only settings (overrides the shared config) |
| `~/.ssh/config.local` | ssh: your `Host` entries (included before the shared defaults, so its settings win) |

### Sign commits with your SSH key

`gpg.format = ssh` is already set. On a machine where you want signed commits, add to `~/.gitconfig.local`:

```ini
[user]
	signingkey = ~/.ssh/id_ed25519.pub
[commit]
	gpgsign = true
```

Then add the same public key to GitHub as a **Signing key** (Settings → SSH and GPG keys).

## Secrets

Keys, tokens and credential files (`.ssh`, `.gnupg`, `.kube`, `.aws`, `.azure`, `gh` and `glab` auth, `.netrc`, `.npmrc` and others) never go in this repo. The only file under `~/.ssh` it manages is `config`. `.chezmoiignore` makes `chezmoi add` refuse them. A pre-commit hook (`hooks/pre-commit`) also blocks key files and token-like strings, and `chezmoi apply` turns that hook on automatically on every machine.

## Repo layout

- `dot_*`, `private_dot_config/`, `private_dot_ssh/`: config files (`.tmpl` = rendered per machine; `private_` keeps `~/.config` at mode 700)
- `.chezmoidata/`: shared alias and package lists
- `.chezmoitemplates/`: alias renderers for zsh and PowerShell
- `dot_claude/`, `dot_copilot/`: Claude Code status line, Copilot CLI instructions
- `run_*`: backup, ssh-config and Ghostty-config migration, install, PowerShell-profile, Windows Terminal font, Claude Code and Copilot CLI settings, and macOS-defaults scripts
- `tests/run.sh`: renders every platform's config on one machine and checks it (needs `chezmoi`, `jq`, `zsh`, `tmux`, `pwsh`, `python3`)
- `.github/workflows/test.yml`: runs the tests on macOS and Ubuntu, and renders and parses the PowerShell templates on Windows
- `docs/`: design and build plan
