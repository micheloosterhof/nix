#!/usr/bin/env bash
# ABOUTME: Activates a NixOS config without a boot entry and reverts to the
# ABOUTME: running system unless a fresh ssh connection confirms it in time.
#
# Run as root on the target, after the system is built into its store:
#   guarded-test.sh start <system>  activate the built <system> store path in
#                                   a detached unit that outlives the ssh session
#   guarded-test.sh confirm         keep the activated config
# `confirm` exits 0 once confirmed, 3 while activation is still running
# (ask again), and 2 when the config is gone: activation failed, or nobody
# confirmed within CONFIRM_SECONDS and the previous system is active again.
set -euo pipefail

STATE=${GUARDED_TEST_STATE:-/run/guarded-test}
CONFIRM_SECONDS=${GUARDED_TEST_CONFIRM_SECONDS:-120}

case "${1:-}" in
start)
  new=${2:?usage: guarded-test.sh start <system>}
  if [ ! -x "$new/bin/switch-to-configuration" ]; then
    echo "$new is not a built NixOS system" >&2
    exit 1
  fi
  if systemctl is-active --quiet guarded-test; then
    echo "an earlier activation is still waiting for its confirmation" >&2
    exit 1
  fi
  old=$(readlink -f /run/current-system)
  rm -rf "$STATE"
  mkdir -p "$STATE"
  systemd-run --unit=guarded-test --collect --quiet --service-type=exec \
    -E LOCALE_ARCHIVE -E PATH \
    bash "$(readlink -f "$0")" activate "$new" "$old"
  echo "activating $new; reverts to $old unless confirmed"
  ;;
activate)
  new=$2
  old=$3
  if ! "$new/bin/switch-to-configuration" test; then
    "$old/bin/switch-to-configuration" test || true
    echo "activation failed; reverted to $old" >"$STATE/gone"
    exit 1
  fi
  touch "$STATE/activated"
  for _ in $(seq "$CONFIRM_SECONDS"); do
    [ -e "$STATE/confirmed" ] && exit 0
    sleep 1
  done
  # Confirm and timeout both claim the decision with an atomic mkdir, so a
  # confirm arriving at the deadline cannot succeed while the host reverts.
  mkdir "$STATE/decided" 2>/dev/null || exit 0
  # No boot entry was written, so a reboot also lands on the old system.
  "$old/bin/switch-to-configuration" test || systemctl reboot
  echo "not confirmed within ${CONFIRM_SECONDS}s; reverted to $old" >"$STATE/gone"
  ;;
confirm)
  if [ -e "$STATE/gone" ]; then
    cat "$STATE/gone" >&2
    exit 2
  fi
  [ -e "$STATE/activated" ] || exit 3
  # A repeated confirm, after an ssh session that dropped on the reply.
  if [ -e "$STATE/confirmed" ]; then
    echo "confirmed"
    exit 0
  fi
  # Lost to the timeout: the revert is running, and the next ask sees gone.
  mkdir "$STATE/decided" 2>/dev/null || exit 3
  touch "$STATE/confirmed"
  echo "confirmed"
  ;;
*)
  echo "usage: guarded-test.sh start <system> | confirm" >&2
  exit 64
  ;;
esac
