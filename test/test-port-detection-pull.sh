#!/usr/bin/env bash
# Tests that port detection pulls the built image only when the buildx driver left it out of the local daemon.

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

GREEN='\033[0;32m'
RED='\033[0;31m'
NC='\033[0m'

TESTS_RUN=0
TESTS_PASSED=0
TESTS_FAILED=0

FN_SRC=$(sed -n '/^pull_for_port_detection()/,/^}/p' "$ROOT_DIR/bin/build")
if [ -z "$FN_SRC" ]; then
  echo -e "${RED}FAILED${NC}: could not extract pull_for_port_detection() from bin/build"
  exit 1
fi
eval "$FN_SRC"

PULLS=$(mktemp)
trap 'rm -f "$PULLS"' EXIT

docker() {
  case "$1" in
    buildx) printf 'Name:          build\nDriver:        %s\n' "$FAKE_DRIVER" ;;
    pull) echo "$2" >> "$PULLS" ;;
  esac
}

# Args: driver, expected pulls
assert_pulls() {
  local driver="$1" expected="$2"
  TESTS_RUN=$((TESTS_RUN + 1))
  echo -n "Testing $driver driver pulls $expected time(s)... "
  : > "$PULLS"
  FAKE_DRIVER="$driver" pull_for_port_detection registry.example.com/app:v1
  local actual
  actual=$(wc -l < "$PULLS" | tr -d ' ')
  if [ "$actual" = "$expected" ]; then
    echo -e "${GREEN}PASSED${NC}"
    TESTS_PASSED=$((TESTS_PASSED + 1))
  else
    echo -e "${RED}FAILED${NC}"
    echo "  pulled $actual time(s)"
    TESTS_FAILED=$((TESTS_FAILED + 1))
  fi
}

assert_pulls docker 0
assert_pulls docker-container 1
assert_pulls remote 1
assert_pulls "" 1

echo ""
echo "Tests run: $TESTS_RUN, passed: $TESTS_PASSED, failed: $TESTS_FAILED"
[ "$TESTS_FAILED" -eq 0 ]
