#!/usr/bin/env bash
# ABOUTME: Tests merge-settings.sh: managed keys win, everything else in the
# ABOUTME: live file survives, and a corrupt live file is never clobbered.
set -euo pipefail

merge=$1
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

fail() {
  echo "FAIL: $1" >&2
  exit 1
}

cat >"$tmp/fragment.json" <<'JSON'
{"env":{"SHELL":"/bin/bash","DISABLE_TELEMETRY":"1"},"permissions":{"deny":["Bash(nc *)"]}}
JSON

# Live file with keys Claude Code wrote itself, plus stale managed values.
cat >"$tmp/live.json" <<'JSON'
{"model":"x","env":{"SHELL":"/bin/zsh","FOO":"1"},"permissions":{"allow":["Bash(ls *)"],"deny":["Bash(old)"]}}
JSON
bash "$merge" "$tmp/fragment.json" "$tmp/live.json"
[ "$(jq -r .model "$tmp/live.json")" = x ] || fail "foreign top-level key lost"
[ "$(jq -r '.permissions.allow[0]' "$tmp/live.json")" = 'Bash(ls *)' ] || fail "allow list lost"
[ "$(jq -r .env.FOO "$tmp/live.json")" = 1 ] || fail "foreign env key lost"
[ "$(jq -r .env.SHELL "$tmp/live.json")" = /bin/bash ] || fail "managed env value not applied"
[ "$(jq -r .env.DISABLE_TELEMETRY "$tmp/live.json")" = 1 ] || fail "new managed env key missing"
[ "$(jq -c .permissions.deny "$tmp/live.json")" = '["Bash(nc *)"]' ] || fail "deny list not replaced wholesale"

# A second run must be a no-op.
cp "$tmp/live.json" "$tmp/first.json"
bash "$merge" "$tmp/fragment.json" "$tmp/live.json"
cmp -s "$tmp/first.json" "$tmp/live.json" || fail "second run changed the file"

# No live file yet: create it from the fragment.
bash "$merge" "$tmp/fragment.json" "$tmp/new/settings.json"
[ "$(jq -r .env.SHELL "$tmp/new/settings.json")" = /bin/bash ] || fail "missing live file not created"

# Bad input fails the run with a clear message, leaves the live file
# untouched, and leaves no temp file behind.
refuses() {
  local why=$1 fragment=$2 live=$3 before err
  before=$(cat "$live")
  if err=$(bash "$merge" "$fragment" "$live" 2>&1); then
    fail "$why: accepted"
  fi
  [[ $err == merge-settings:* ]] || fail "$why: unclear error: $err"
  [ "$(cat "$live")" = "$before" ] || fail "$why: live file clobbered"
  [ -z "$(find "$(dirname "$live")" -name '.settings.*')" ] || fail "$why: temp file left behind"
}
echo '{not json' >"$tmp/bad.json"
refuses "corrupt live file" "$tmp/fragment.json" "$tmp/bad.json"
echo '[]' >"$tmp/array.json"
refuses "non-object live file" "$tmp/fragment.json" "$tmp/array.json"
echo '{' >"$tmp/badfragment.json"
refuses "corrupt fragment" "$tmp/badfragment.json" "$tmp/live.json"

# --union keeps existing live array entries while ensuring fragment entries are
# present (deduplicated), without relaxing wholesale replacement of other arrays.
cat >"$tmp/agy-frag.json" <<'JSON'
{"permissions":{"allow":["read_file(/nix/store/*)"],"deny":["command(nc)"]}}
JSON
cat >"$tmp/agy-live.json" <<'JSON'
{"model":"neon","permissions":{"allow":["command(git)","read_file(/nix/store/*)"],"deny":["command(old)"]}}
JSON
bash "$merge" --union permissions.allow "$tmp/agy-frag.json" "$tmp/agy-live.json"
[ "$(jq -r .model "$tmp/agy-live.json")" = neon ] || fail "union: foreign top-level key lost"
[ "$(jq -c .permissions.allow "$tmp/agy-live.json")" = '["command(git)","read_file(/nix/store/*)"]' ] || fail "union: allow list not merged cleanly"
[ "$(jq -c .permissions.deny "$tmp/agy-live.json")" = '["command(nc)"]' ] || fail "union: non-unioned deny list not replaced"
cp "$tmp/agy-live.json" "$tmp/agy-first.json"
bash "$merge" --union permissions.allow "$tmp/agy-frag.json" "$tmp/agy-live.json"
cmp -s "$tmp/agy-first.json" "$tmp/agy-live.json" || fail "union: second run changed the file"

# Wrong argument count is a usage error.
if bash "$merge" "$tmp/fragment.json" 2>/dev/null; then
  fail "missing argument accepted"
fi

echo ok
