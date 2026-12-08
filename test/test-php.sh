#!/usr/bin/env bash
# Tests for lib/php.sh: FrankenPHP image selection, ext-* installs in both
# stages, and the ini file PHP actually loads.

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

GREEN='\033[0;32m'
RED='\033[0;31m'
NC='\033[0m'

TESTS_RUN=0
TESTS_PASSED=0
TESTS_FAILED=0

source "$ROOT_DIR/lib/common.sh"
source "$ROOT_DIR/lib/php.sh"

assert() {
  local test_name="$1"
  local condition="$2"
  TESTS_RUN=$((TESTS_RUN + 1))
  echo -n "Testing $test_name... "
  if eval "$condition"; then
    echo -e "${GREEN}PASSED${NC}"
    TESTS_PASSED=$((TESTS_PASSED + 1))
  else
    echo -e "${RED}FAILED${NC}"
    TESTS_FAILED=$((TESTS_FAILED + 1))
  fi
}

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

php_get_images 8.5 false >/dev/null 2>&1
assert "8.5 uses FrankenPHP 8.5" '[ "$BUILD_IMAGE" = "dunglas/frankenphp:builder-php8.5" ] && [ "$RUNTIME_IMAGE" = "dunglas/frankenphp:php8.5" ]'

php_get_images 8.4.3 false >/dev/null 2>&1
assert "a full version is used as is" '[ "$RUNTIME_IMAGE" = "dunglas/frankenphp:php8.4.3" ]'

php_get_images 8.1 false >/dev/null 2>&1
assert "8.1 falls back to 8.2" '[ "$RUNTIME_IMAGE" = "dunglas/frankenphp:php8.2" ]'

mkdir -p "$TMP/ext" "$TMP/plain"
echo '{"require":{"php":">=8.2","ext-pdo_pgsql":"*","ext-intl":"*"}}' > "$TMP/ext/composer.json"
echo '{"require":{"php":">=8.2"}}' > "$TMP/plain/composer.json"

php_generate_builder "$TMP/builder" "$TMP/ext" "" 2>/dev/null
assert "builder installs ext-* with install-php-extensions" 'grep -q "install-php-extensions" "$TMP/builder" && ! grep -q "docker-php-ext-install" "$TMP/builder"'

php_generate_runtime_base "$TMP/runtime" "dunglas/frankenphp:php8.4" "$TMP/ext"
assert "runtime installs ext-*" 'grep -q "for ext in intl pdo_pgsql" "$TMP/runtime"'
assert "runtime installs them before copying the app" '[ "$(grep -n "install-php-extensions" "$TMP/runtime" | cut -d: -f1)" -lt "$(grep -n "COPY --from=builder" "$TMP/runtime" | cut -d: -f1)" ]'

php_generate_runtime_base "$TMP/runtime-plain" "dunglas/frankenphp:php8.4" "$TMP/plain"
assert "no install step without ext-*" '! grep -q "install-php-extensions" "$TMP/runtime-plain"'

php_generate_runtime "$TMP/runtime-ini" "$TMP/plain"
assert "ini settings go where PHP reads them" 'grep -q "\$PHP_INI_DIR/conf.d/zz-lyngpacks.ini" "$TMP/runtime-ini" && ! grep -q "/usr/local/lib/php.ini" "$TMP/runtime-ini"'

echo ""
echo "Results: $TESTS_PASSED/$TESTS_RUN passed"
[ "$TESTS_FAILED" -eq 0 ]
