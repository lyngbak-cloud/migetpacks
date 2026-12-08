#!/usr/bin/env bash

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

GREEN='\033[0;32m'
RED='\033[0;31m'
NC='\033[0m'

cd "$ROOT_DIR"

FAILED=0

leftovers=$(git grep -n -i 'migetpacks' -- . ':!docs' ':!test/test-branding.sh' \
  | grep -v -E '^\.github/workflows/release\.yml:[0-9]+:.*miget/migetpacks:' \
  | grep -v -E '^Dockerfile(\.alpine)?:[0-9]+:(ARG MIGETPACKS_VERSION=""|ENV LYNGPACKS_VERSION=\$\{LYNGPACKS_VERSION:-\$MIGETPACKS_VERSION\}|ENV MIGETPACKS_VERSION=\$\{LYNGPACKS_VERSION\})$' \
  | grep -v -E '^bin/build:[0-9]+:.*"\$\{LYNGPACKS_VERSION:-\$\{MIGETPACKS_VERSION:-\}\}"' \
  | grep -v -E '^README\.md:[0-9]+:.*formerly Migetpacks' || true)

if [ -n "$leftovers" ]; then
  echo -e "${RED}FAILED${NC} old product name outside the allow-list:"
  echo "$leftovers"
  FAILED=1
else
  echo -e "${GREEN}PASSED${NC} no old product name outside the allow-list"
fi

dashes=$(grep -n -e $'\xe2\x80\x94' -e $'\xe2\x80\x93' README.md || true)

if [ -n "$dashes" ]; then
  echo -e "${RED}FAILED${NC} long dash in README.md:"
  echo "$dashes"
  FAILED=1
else
  echo -e "${GREEN}PASSED${NC} no long dash in README.md"
fi

for tag in 'miget/migetpacks:${{ steps.version.outputs.version }}' 'miget/migetpacks:latest' \
           'miget/migetpacks:${{ steps.version.outputs.version }}-alpine' 'miget/migetpacks:latest-alpine'; do
  if grep -q -F -x "            $tag" .github/workflows/release.yml; then
    echo -e "${GREEN}PASSED${NC} release pushes $tag"
  else
    echo -e "${RED}FAILED${NC} release does not push $tag"
    FAILED=1
  fi
done

mirror='docker buildx imagetools create -t "lyngbak/lyngpacks:${tag}" "miget/migetpacks:${tag}"'
tags='for tag in "${VERSION}" latest "${VERSION}-alpine" latest-alpine; do'
if grep -q -F "$mirror" .github/workflows/release.yml && grep -q -F "$tags" .github/workflows/release.yml; then
  echo -e "${GREEN}PASSED${NC} release copies all four tags to lyngbak/lyngpacks"
else
  echo -e "${RED}FAILED${NC} release does not copy all four tags to lyngbak/lyngpacks"
  FAILED=1
fi

copy_job=$(sed -n '/^  publish-lyngbak:/,$p' .github/workflows/release.yml)
if echo "$copy_job" | grep -q -F 'needs: release' \
   && echo "$copy_job" | grep -q -F "$mirror" \
   && echo "$copy_job" | grep -q -F 'VERSION: ${{ needs.release.outputs.version }}' \
   && grep -q -F 'version: ${{ steps.version.outputs.version }}' .github/workflows/release.yml; then
  echo -e "${GREEN}PASSED${NC} the copy runs in its own job after the release job"
else
  echo -e "${RED}FAILED${NC} the copy does not run in its own job after the release job"
  FAILED=1
fi

for df in Dockerfile Dockerfile.alpine; do
  if grep -q -x -F 'ARG MIGETPACKS_VERSION=""' "$df" \
     && grep -q -x -F 'ENV LYNGPACKS_VERSION=${LYNGPACKS_VERSION:-$MIGETPACKS_VERSION}' "$df" \
     && grep -q -x -F 'ENV MIGETPACKS_VERSION=${LYNGPACKS_VERSION}' "$df"; then
    echo -e "${GREEN}PASSED${NC} $df accepts and sets MIGETPACKS_VERSION"
  else
    echo -e "${RED}FAILED${NC} $df does not accept and set MIGETPACKS_VERSION"
    FAILED=1
  fi
done

if grep -q -F '"${LYNGPACKS_VERSION:-${MIGETPACKS_VERSION:-}}"' bin/build; then
  echo -e "${GREEN}PASSED${NC} bin/build falls back to MIGETPACKS_VERSION"
else
  echo -e "${RED}FAILED${NC} bin/build does not fall back to MIGETPACKS_VERSION"
  FAILED=1
fi

if grep -q -x -F '  group: release' .github/workflows/release.yml \
   && grep -q -x -F '  cancel-in-progress: false' .github/workflows/release.yml \
   && grep -q -x -F '          ref: main' .github/workflows/release.yml; then
  echo -e "${GREEN}PASSED${NC} releases run one at a time from the latest main"
else
  echo -e "${RED}FAILED${NC} releases can run at the same time or from an old commit"
  FAILED=1
fi

old_site=$(grep -n -F 'miget.com' README.md || true)
if [ -n "$old_site" ]; then
  echo -e "${RED}FAILED${NC} old site link in README.md:"
  echo "$old_site"
  FAILED=1
else
  echo -e "${GREEN}PASSED${NC} no old site link in README.md"
fi

exit $FAILED
