# Test helpers. Sourced by tests/run.sh.
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
EMPTY_CFG="$(mktemp -d)/chezmoi.toml"; : > "$EMPTY_CFG"   # own dir: chezmoi protects its config dir
DEFAULT_DATA='{"name":"Test User","email":"t@example.com","work":false}'
MAC='{"os":"darwin","wsl":false}'
LINUX='{"os":"linux","wsl":false}'
WSL='{"os":"linux","wsl":true}'
WIN='{"os":"windows","wsl":false}'

# render <source-file> [override-json] — render a template with default data merged under override.
render() {
  local file="$1" override="${2:-{\}}"
  local data
  data="$(jq -cn --argjson a "$DEFAULT_DATA" --argjson b "$override" '$a * $b')"
  chezmoi --source "$REPO" --config "$EMPTY_CFG" --config-format toml execute-template --override-data "$data" < "$REPO/$file"
}

assert_contains() {
  if ! grep -qE -- "$2" <<<"$1"; then
    echo "  FAIL [${CURRENT_TEST:-?}]: expected to find: $2"; return 1
  fi
}

assert_not_contains() {
  if grep -qE -- "$2" <<<"$1"; then
    echo "  FAIL [${CURRENT_TEST:-?}]: expected NOT to find: $2"; return 1
  fi
}

# pwsh_parses <file> — exit 0 if PowerShell parses the file with no errors.
pwsh_parses() {
  pwsh -NoProfile -NonInteractive -Command "
    \$e = \$null
    [System.Management.Automation.Language.Parser]::ParseFile('$1', [ref]\$null, [ref]\$e) | Out-Null
    if (\$e.Count) { \$e | ForEach-Object { Write-Output \$_.Message }; exit 1 }"
}

# render_str <template-text> [override-json] — render an inline template (e.g. to include a partial).
render_str() {
  local override="${2:-{\}}" data
  data="$(jq -cn --argjson a "$DEFAULT_DATA" --argjson b "$override" '$a * $b')"
  chezmoi --source "$REPO" --config "$EMPTY_CFG" --config-format toml execute-template --override-data "$data" "$1"
}
