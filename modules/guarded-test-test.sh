#!/usr/bin/env bash
# ABOUTME: Tests guarded-test.sh: a confirmed activation stays, a failed one
# ABOUTME: reports gone, and a confirm that races the timeout never wins.
set -euo pipefail

guarded=$1
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export GUARDED_TEST_STATE=$tmp/state

fail() {
  echo "FAIL: $1" >&2
  exit 1
}

# A fake system whose switch-to-configuration runs the given shell body.
system() {
  mkdir -p "$tmp/$1/bin"
  printf '#!/usr/bin/env bash\n%s\n' "$2" >"$tmp/$1/bin/switch-to-configuration"
  chmod +x "$tmp/$1/bin/switch-to-configuration"
}

wait_for() {
  for _ in $(seq 100); do
    [ -e "$1" ] && return 0
    sleep 0.1
  done
  fail "timed out waiting for $1"
}

confirm_status() {
  status=0
  bash "$guarded" confirm >/dev/null 2>&1 || status=$?
  echo "$status"
}

reset() {
  rm -rf "$GUARDED_TEST_STATE" "$tmp/reverted" "$tmp/release"
  mkdir -p "$GUARDED_TEST_STATE"
}

system good 'exit 0'
system bad 'exit 1'
system old "touch $tmp/reverted; while [ ! -e $tmp/release ]; do sleep 0.1; done"

# Confirmed in time: activation exits 0 and the old system never runs.
reset
GUARDED_TEST_CONFIRM_SECONDS=30 bash "$guarded" activate "$tmp/good" "$tmp/old" &
pid=$!
wait_for "$GUARDED_TEST_STATE/activated"
[ "$(confirm_status)" = 0 ] || fail "confirm after activation did not succeed"
[ "$(confirm_status)" = 0 ] || fail "a repeated confirm did not succeed"
wait "$pid" || fail "confirmed activation exited non-zero"
[ ! -e "$tmp/reverted" ] || fail "confirmed activation reverted"

# Failed activation: reverts, and confirm reports the config gone.
reset
touch "$tmp/release"
bash "$guarded" activate "$tmp/bad" "$tmp/old" 2>/dev/null && fail "failed activation exited 0"
[ -e "$tmp/reverted" ] || fail "failed activation did not revert"
[ "$(confirm_status)" = 2 ] || fail "confirm after failed activation did not report gone"

# Timeout: a confirm that arrives while the revert runs must not succeed.
reset
GUARDED_TEST_CONFIRM_SECONDS=1 bash "$guarded" activate "$tmp/good" "$tmp/old" &
pid=$!
wait_for "$tmp/reverted"
status=$(confirm_status)
[ "$status" != 0 ] || fail "confirm during the revert reported success"
touch "$tmp/release"
wait "$pid" || true
[ "$(confirm_status)" = 2 ] || fail "confirm after the revert did not report gone"

echo "guarded-test: all tests passed"
