#!/usr/bin/env bash
#
# Tests the step of .github/workflows/ci-plugin.yml that turns a plugin's
# Requires PHP and the wp-versions input into the PHPUnit and php -l matrices.
# The step's own script is taken from the workflow file and run against sample
# plugins, so what is tested is what runs.
#
# Needs bash, jq and Ruby (for its YAML parser), which GitHub's Ubuntu runners
# and macOS have, and no network.
#
# Usage: tests/test-ci-plugin.sh

set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORKFLOW="${ROOT}/.github/workflows/ci-plugin.yml"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

passed=0
failed=0
ok() { passed=$((passed + 1)); echo "ok    $1"; }
no() { failed=$((failed + 1)); echo "FAIL  $1"; }
show() { printf '%s\n' "$1" | sed 's/^/        /'; }

for tool in jq ruby; do
  command -v "$tool" > /dev/null || { echo "This test needs ${tool}." >&2; exit 2; }
done

# The script of the matrix job's step with id "versions".
ruby -ryaml -e '
  steps = YAML.load_file(ARGV[0]).fetch("jobs").fetch("matrix").fetch("steps")
  step = steps.find { |s| s["id"] == "versions" } or abort "no step with id versions"
  print step.fetch("run")
' "$WORKFLOW" > "${WORK}/matrix.sh" || { echo "Couldn't read the matrix step from ${WORKFLOW}." >&2; exit 2; }

# plugin SLUG REQUIRES_PHP: a sample plugin whose main file is SLUG.php.
plugin() {
  P="${WORK}/plugin"
  rm -rf "$P"
  mkdir -p "$P"
  printf '%s\n' '<?php' '/**' ' * Plugin Name: Sample' " * Requires PHP: $2" ' */' > "${P}/$1.php"
}

# run SLUG WP_VERSIONS PHP_NEWEST: run the step; sets code, out (its outputs)
# and err.
run() {
  : > "${WORK}/output"
  : > "${WORK}/summary"
  if (cd "$P" && SLUG="$1" WP_VERSIONS="$2" PHP_NEWEST="$3" \
      GITHUB_OUTPUT="${WORK}/output" GITHUB_STEP_SUMMARY="${WORK}/summary" \
      bash "${WORK}/matrix.sh" > /dev/null 2> "${WORK}/err"); then
    code=0
  else
    code=$?
  fi
  out="$(cat "${WORK}/output")"
  err="$(cat "${WORK}/err")"
}

# output NAME KEY VALUE: the last run succeeded and set output KEY to VALUE.
output() {
  local got
  got="$(printf '%s\n' "$out" | sed -n "s/^$2=//p")"
  if [ "$code" -ne 0 ]; then
    no "$1 (exit ${code})"; show "$err"
  elif [ "$got" != "$3" ]; then
    no "$1 ($2 is '${got}', wanted '$3')"; show "$out"
  else
    ok "$1"
  fi
}

# refused NAME TEXT: the last run failed, set no outputs and said TEXT.
refused() {
  if [ "$code" -eq 0 ]; then
    no "$1 (it succeeded)"; show "$out"
  elif [ -n "$out" ]; then
    no "$1 (it failed but set outputs)"; show "$out"
  elif ! printf '%s' "$err" | grep -qF -- "$2"; then
    no "$1 (no '$2' in its error)"; show "$err"
  else
    ok "$1"
  fi
}

echo "# the matrices"

plugin sample 8.1
run sample '["6.9", "7.1", "7.2"]' 8.6
output "the floor comes from Requires PHP" php-floor 8.1
output "the newest WordPress" wp-newest 7.2
output "PHPUnit: the floor on every WordPress version, then php-newest on the newest" tests \
  '[{"php":"8.1","wp":"6.9"},{"php":"8.1","wp":"7.1"},{"php":"8.1","wp":"7.2"},{"php":"8.6","wp":"7.2"}]'
output "php -l: every PHP version from the floor to php-newest" syntax '["8.1","8.2","8.3","8.4","8.5","8.6"]'

run sample '["7.2", "6.9", "7.1", "7.2"]' 8.6
output "wp-versions in any order, with a repeat" tests \
  '[{"php":"8.1","wp":"6.9"},{"php":"8.1","wp":"7.1"},{"php":"8.1","wp":"7.2"},{"php":"8.6","wp":"7.2"}]'

run sample '["6.10", "6.9"]' 8.6
output "WordPress versions compare as numbers, not text" wp-newest 6.10

plugin sample 8.6
run sample '["7.2"]' 8.6
output "php-newest equal to the floor adds no second run" tests '[{"php":"8.6","wp":"7.2"}]'
output "... and php -l runs on that one version" syntax '["8.6"]'

plugin sample 8.2.0
run sample '["7.2"]' 8.4
output "Requires PHP with a patch version" php-floor 8.2

echo
echo "# refusals"

plugin sample 8.1
run other '["7.2"]' 8.6
refused "a slug that isn't the main file's name" "There is no other.php"

run sample '7.2' 8.6
refused "wp-versions that isn't a JSON array" "wp-versions must be a JSON array"

run sample '[]' 8.6
refused "an empty wp-versions" "wp-versions must be a JSON array"

run sample '["7.2", "latest"]' 8.6
refused "a WordPress version that isn't a number" "wp-versions must be a JSON array"

run sample '["7.2"]' latest
refused "php-newest that isn't a version" "php-newest must look like 8.6"

run sample '["7.2"]' 8.0
refused "php-newest below Requires PHP" "php-newest 8.0 must be the same major version as Requires PHP 8.1"

run sample '["7.2"]' 9.0
refused "php-newest in another major version" "php-newest 9.0 must be the same major version"

printf '%s\n' '<?php' '/* Plugin Name: Sample */' > "${P}/sample.php"
run sample '["7.2"]' 8.6
refused "no Requires PHP in the header" "Requires PHP must look like 8.1"

echo
echo "${passed} passed, ${failed} failed."
[ "$failed" -eq 0 ]
