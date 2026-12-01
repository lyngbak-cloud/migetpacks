#!/usr/bin/env bash
# Tests for the Node.js parts of the Ruby builder: skipping the secondary Node.js build
# when assets:precompile runs it anyway, and leaving node_modules out on request.

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

source "$ROOT_DIR/lib/common.sh"
source "$ROOT_DIR/lib/buildpacks.sh"
source "$ROOT_DIR/lib/ruby.sh"

GREEN='\033[0;32m'
RED='\033[0;31m'
NC='\033[0m'

TESTS_RUN=0
TESTS_PASSED=0
TESTS_FAILED=0

WORK_DIR=$(mktemp -d)
trap 'rm -rf "$WORK_DIR"' EXIT

get_cache_id() { echo "$1"; }
LANG_NORMALIZED=ruby
ADDITIONAL_LANGS=(nodejs)

# Args: name, gems (space separated), package.json scripts as JSON, [has_assets]
make_app() {
  local dir="$WORK_DIR/$1"
  mkdir -p "$dir"
  touch "$dir/Rakefile" "$dir/Gemfile"
  [ "${4:-true}" = true ] && mkdir -p "$dir/app/assets"
  {
    echo "GEM"
    echo "  specs:"
    for gem in $2; do echo "    $gem (1.0.0)"; done
  } > "$dir/Gemfile.lock"
  echo "{\"scripts\": $3}" > "$dir/package.json"
  echo "$dir"
}

# Args: test name, expected (skipped|kept), app dir, [VAR=value ...]
assert_node_build() {
  local test_name="$1" expected="$2" app_dir="$3"
  shift 3
  local dockerfile="$WORK_DIR/Dockerfile.$TESTS_RUN" actual=kept

  TESTS_RUN=$((TESTS_RUN + 1))
  echo -n "Testing $test_name... "
  (
    # The generators end on `[ ... ] && ...` lines, which return non-zero; bin/build runs them without -e
    set +e
    for assignment in "$@"; do export "$assignment"; done
    ruby_generate_builder "$dockerfile" "$app_dir" "" "" "" false
  ) >/dev/null
  grep -q "# Build: Node.js assets" "$dockerfile" || actual=skipped

  if [ "$actual" = "$expected" ]; then
    echo -e "${GREEN}PASSED${NC}"
    TESTS_PASSED=$((TESTS_PASSED + 1))
  else
    echo -e "${RED}FAILED${NC}"
    echo "  expected the Node.js build to be $expected, it was $actual"
    TESTS_FAILED=$((TESTS_FAILED + 1))
  fi
}

vite=$(make_app vite "vite_rails vite_ruby" '{"build": "vite build", "dev": "vite dev"}')
vite_bin=$(make_app vite-bin "vite_ruby" '{"build": "bin/vite build"}')
vite_extra=$(make_app vite-extra "vite_ruby" '{"build": "tsc && vite build"}')
vite_no_assets=$(make_app vite-no-assets "vite_ruby" '{"build": "vite build"}' false)
js=$(make_app jsbundling "jsbundling-rails" '{"build": "esbuild app/javascript/*.* --bundle --outdir=app/assets/builds"}')
js_postbuild=$(make_app js-postbuild "jsbundling-rails" '{"build": "esbuild app/javascript/*.*", "heroku-postbuild": "yarn build"}')
js_prod=$(make_app js-prod "jsbundling-rails" '{"build": "esbuild app/javascript/*.*", "build:prod": "esbuild --minify app/javascript/*.*"}')
css=$(make_app cssbundling "cssbundling-rails" '{"build": "webpack", "build:css": "tailwindcss -o app/assets/builds/application.css"}')
plain=$(make_app plain "rails" '{"build": "vite build"}')

assert_node_build "vite_ruby with a plain vite build script" skipped "$vite"
assert_node_build "vite_ruby with bin/vite build" skipped "$vite_bin"
assert_node_build "vite_ruby with a build script that does more" kept "$vite_extra"
assert_node_build "vite_ruby with the precompile extension off" kept "$vite" VITE_RUBY_SKIP_ASSETS_PRECOMPILE_EXTENSION=true
assert_node_build "vite_ruby without Rails assets" kept "$vite_no_assets"
assert_node_build "jsbundling-rails" skipped "$js"
assert_node_build "jsbundling-rails with SKIP_JS_BUILD" kept "$js" SKIP_JS_BUILD=1
assert_node_build "jsbundling-rails with SKIP_JS_BUILD empty" kept "$js" SKIP_JS_BUILD=
assert_node_build "jsbundling-rails with heroku-postbuild" kept "$js_postbuild"
assert_node_build "jsbundling-rails with build:prod" kept "$js_prod"
assert_node_build "cssbundling-rails, which runs build:css only" kept "$css"
assert_node_build "no bundling gem" kept "$plain"

# Args: test name, expected (kept|removed), [VAR=value ...]
assert_node_modules() {
  local test_name="$1" expected="$2"
  shift 2
  local dockerfile="$WORK_DIR/Dockerfile.$TESTS_RUN" actual=kept

  TESTS_RUN=$((TESTS_RUN + 1))
  echo -n "Testing $test_name... "
  (
    set +e
    for assignment in "$@"; do export "$assignment"; done
    ruby_generate_builder "$dockerfile" "$vite" "" "" "" false
  ) >/dev/null
  grep -qx "RUN rm -rf node_modules" "$dockerfile" && actual=removed

  if [ "$actual" = "$expected" ]; then
    echo -e "${GREEN}PASSED${NC}"
    TESTS_PASSED=$((TESTS_PASSED + 1))
  else
    echo -e "${RED}FAILED${NC}"
    echo "  expected node_modules to be $expected, it was $actual"
    TESTS_FAILED=$((TESTS_FAILED + 1))
  fi
}

assert_node_modules "node_modules kept by default" kept
assert_node_modules "node_modules kept with RUBY_NODE_MODULES_IN_IMAGE=true" kept RUBY_NODE_MODULES_IN_IMAGE=true
assert_node_modules "node_modules removed with RUBY_NODE_MODULES_IN_IMAGE=false" removed RUBY_NODE_MODULES_IN_IMAGE=false

echo ""
echo "Tests run: $TESTS_RUN, passed: $TESTS_PASSED, failed: $TESTS_FAILED"
[ "$TESTS_FAILED" -eq 0 ]
