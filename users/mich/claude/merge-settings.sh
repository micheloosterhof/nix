#!/usr/bin/env bash
# ABOUTME: Merges an authored agent settings fragment into the live
# ABOUTME: settings.json, which the agent itself also writes to.
set -euo pipefail

union_paths=()
while [ $# -gt 0 ]; do
  case "$1" in
  --union)
    if [ $# -lt 2 ]; then
      echo "usage: merge-settings.sh [--union DOT.PATH]... FRAGMENT.json TARGET.json" >&2
      exit 2
    fi
    union_paths+=("$2")
    shift 2
    ;;
  --)
    shift
    break
    ;;
  -*)
    echo "merge-settings: unknown option: $1" >&2
    exit 2
    ;;
  *)
    break
    ;;
  esac
done

if [ $# -ne 2 ]; then
  echo "usage: merge-settings.sh [--union DOT.PATH]... FRAGMENT.json TARGET.json" >&2
  exit 2
fi
fragment=$1
target=$2

# Only JSON objects can be merged; anything else is refused so a damaged
# file is never overwritten.
is_object() {
  jq -e 'type == "object"' "$1" >/dev/null 2>&1
}

is_object "$fragment" || {
  echo "merge-settings: $fragment is not a JSON object" >&2
  exit 1
}
if [ -e "$target" ]; then
  is_object "$target" || {
    echo "merge-settings: $target is not a JSON object, leaving it alone" >&2
    exit 1
  }
else
  mkdir -p "$(dirname "$target")"
  echo '{}' >"$target"
fi

tmp=$(mktemp "$(dirname "$target")/.settings.XXXXXX")
trap 'rm -f "$tmp"' EXIT

union_json='[]'
if [ ${#union_paths[@]} -gt 0 ]; then
  union_json=$(printf '%s\n' "${union_paths[@]}" | jq -R . | jq -s .)
fi

# `*` merges objects recursively; on scalars and arrays the fragment wins,
# except array paths named with --union which keep live entries alongside
# fragment entries (deduplicated).
jq --indent 2 --argjson unions "$union_json" -s '
  .[0] as $live
  | .[1] as $frag
  | reduce $unions[] as $dot ($live * $frag;
      ($dot | split(".")) as $p
      | setpath($p; (($live | getpath($p) // []) + ($frag | getpath($p) // []) | unique))
    )
' "$target" "$fragment" >"$tmp"
if ! cmp -s "$tmp" "$target"; then
  mv "$tmp" "$target"
fi
