#!/usr/bin/env bash
set -e
set -o pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

GREEN='\033[0;32m'
RED='\033[0;31m'
NC='\033[0m'

TESTS_RUN=0
TESTS_PASSED=0
TESTS_FAILED=0

DETECT_PORTS_SRC=$(sed -n '/^detect_ports()/,/^}/p' "$ROOT_DIR/bin/build")
if [ -z "$DETECT_PORTS_SRC" ]; then
  echo -e "${RED}FAILED${NC}: could not extract detect_ports() from bin/build"
  exit 1
fi
eval "$DETECT_PORTS_SRC"

assert() {
  local test_name="$1"
  local condition="$2"
  local detail="$3"
  TESTS_RUN=$((TESTS_RUN + 1))
  echo -n "Testing $test_name... "
  if eval "$condition"; then
    echo -e "${GREEN}PASSED${NC}"
    TESTS_PASSED=$((TESTS_PASSED + 1))
  else
    echo -e "${RED}FAILED${NC}"
    [ -n "$detail" ] && echo "  $detail"
    TESTS_FAILED=$((TESTS_FAILED + 1))
  fi
}

WORK_DIR="$(mktemp -d)"
trap 'rm -rf "$WORK_DIR"' EXIT
DOCKER_LOG="$WORK_DIR/docker.log"
PULLED="$WORK_DIR/pulled"

docker() {
  echo "$*" >> "$DOCKER_LOG"
  case "$1 $2" in
    "buildx imagetools")
      [ -n "$REGISTRY_IMAGE" ] || return 1
      printf '%s\n' "$REGISTRY_IMAGE"
      ;;
    "pull "*)
      [ "$PULLABLE" = "true" ] || return 1
      touch "$PULLED"
      ;;
    "inspect "*)
      [ "$LOADED" = "true" ] || [ -e "$PULLED" ] || return 1
      printf '%s\n' "$LOCAL_PORTS"
      ;;
  esac
}

scenario() {
  : > "$DOCKER_LOG"
  rm -f "$PULLED"
  PUSH_IMAGE="true"
  DOCKER_PLATFORM="linux/amd64"
  REGISTRY_IMAGE=""
  PULLABLE="false"
  LOADED="false"
  LOCAL_PORTS="null"
}

ROOTFS='{"type":"layers","diff_ids":["sha256:f2ae20e511b0c27107892c0ecfb9a6b35f7b54da958326ec5e570443c8484c32"]}'
SINGLE_PLATFORM='{"architecture":"amd64","os":"linux","config":{"ExposedPorts":{"5000/tcp":{},"8080/tcp":{},"9090/udp":{}},"WorkingDir":"/"},"rootfs":'"$ROOTFS"'}'
NO_EXPOSE='{"architecture":"amd64","os":"linux","config":{"WorkingDir":"/"},"rootfs":'"$ROOTFS"'}'
MULTI_PLATFORM='{"linux/amd64":{"architecture":"amd64","os":"linux","config":{"ExposedPorts":{"8080/tcp":{}}},"rootfs":'"$ROOTFS"'},"linux/arm64":{"architecture":"arm64","os":"linux","config":{"ExposedPorts":{"7000/tcp":{}}},"rootfs":'"$ROOTFS"'}}'

scenario
REGISTRY_IMAGE="$SINGLE_PLATFORM"
PORTS=$(detect_ports registry.test/app:1) || true
assert "pushed image: ports come from the registry" \
  '[ "$PORTS" = "[\"5000/tcp\",\"8080/tcp\",\"9090/udp\"]" ]' \
  "got: $PORTS"
assert "pushed image: the image is not pulled" \
  '! grep -q "^pull " "$DOCKER_LOG"' \
  "docker calls: $(tr '\n' ';' < "$DOCKER_LOG")"

scenario
REGISTRY_IMAGE="$MULTI_PLATFORM"
DOCKER_PLATFORM="linux/arm64"
PORTS=$(detect_ports registry.test/app:1) || true
assert "pushed multi-platform image: ports of the build platform" \
  '[ "$PORTS" = "[\"7000/tcp\"]" ]' \
  "got: $PORTS"

scenario
REGISTRY_IMAGE="$NO_EXPOSE"
PORTS=$(detect_ports registry.test/app:1) || true
assert "pushed image without EXPOSE: no ports" \
  '[ "$PORTS" = "[]" ]' \
  "got: $PORTS"
assert "pushed image without EXPOSE: the registry answer is final" \
  'grep -q "^buildx imagetools inspect registry.test/app:1 " "$DOCKER_LOG" && ! grep -q "^pull " "$DOCKER_LOG"' \
  "docker calls: $(tr '\n' ';' < "$DOCKER_LOG")"

scenario
PULLABLE="true"
LOCAL_PORTS='{"3000/tcp":{}}'
PORTS=$(detect_ports registry.test/app:1) || true
assert "registry lookup fails: falls back to pulling the image" \
  '[ "$PORTS" = "[\"3000/tcp\"]" ]' \
  "got: $PORTS"

scenario
PUSH_IMAGE="false"
LOADED="true"
LOCAL_PORTS='{"5000/tcp":{}}'
PORTS=$(detect_ports app:local) || true
assert "loaded image: ports come from the local image" \
  '[ "$PORTS" = "[\"5000/tcp\"]" ]' \
  "got: $PORTS"
assert "loaded image: the registry is not queried" \
  '! grep -q "^buildx imagetools" "$DOCKER_LOG"' \
  "docker calls: $(tr '\n' ';' < "$DOCKER_LOG")"

echo ""
echo "Results: $TESTS_PASSED/$TESTS_RUN passed"
[ "$TESTS_FAILED" -eq 0 ]
