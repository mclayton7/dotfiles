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
