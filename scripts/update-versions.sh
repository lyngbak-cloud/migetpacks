#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="${1:-$ROOT_DIR/lib/versions.json}"
SOAK_DAYS="${SOAK_DAYS:-180}"
TODAY="$(date -u +%F)"

soak_cutoff() {
  date -u -d "$TODAY - $SOAK_DAYS days" +%F 2>/dev/null || date -u -v-"${SOAK_DAYS}"d +%F
}

tag_exists() {
  local repo="$1" tag="$2" code
  code=$(curl -s -o /dev/null -w '%{http_code}' --retry 3 --max-time 20 \
    "https://hub.docker.com/v2/repositories/${repo}/tags/${tag}")
  [ "$code" = "200" ]
}

cycles() {
  local product="$1" filter="$2"
  curl -fsS --retry 3 --max-time 30 "https://endoflife.date/api/${product}.json" | \
    jq -r --arg today "$TODAY" --arg cutoff "$(soak_cutoff)" "
      .[]
      | select((.eol == false) or ((.eol | type) == \"string\" and .eol > \$today))
      | select(${filter})
      | .cycle"
}

lines_for() {
  local product="$1" filter="$2"
  shift 2
  local cycle ok check
  for cycle in $(cycles "$product" "$filter"); do
    ok=true
    for check in "$@"; do
      tag_exists "${check%%:*}" "$(printf "${check#*:}" "$cycle")" || ok=false
    done
    [ "$ok" = true ] && echo "$cycle"
  done | sort -V | jq -R . | jq -c -s .
}

SOAKED='.releaseDate <= $cutoff'
NODE_LTS='((.lts | type) == "string") and .lts <= $today'

node_lines=$(lines_for nodejs "$NODE_LTS" 'library/node:%s' 'library/node:%s-slim')
python_lines=$(lines_for python "$SOAKED" 'library/python:%s' 'library/python:%s-slim')
ruby_lines=$(lines_for ruby "$SOAKED" 'library/ruby:%s' 'library/ruby:%s-slim')
php_lines=$(lines_for php "$SOAKED" 'dunglas/frankenphp:php%s' 'dunglas/frankenphp:builder-php%s')

for lines in "$node_lines" "$python_lines" "$ruby_lines" "$php_lines"; do
  if [ "$(echo "$lines" | jq 'length')" -lt 2 ]; then
    echo "refusing to write: a runtime resolved to fewer than two lines" >&2
    exit 1
  fi
done

jq -n \
  --argjson nodejs "$node_lines" \
  --argjson python "$python_lines" \
  --argjson ruby "$ruby_lines" \
  --argjson php "$php_lines" \
  '{nodejs: {lines: $nodejs}, python: {lines: $python}, ruby: {lines: $ruby}, php: {lines: $php}}' > "$OUT"

cat "$OUT"
