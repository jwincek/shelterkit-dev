#!/usr/bin/env bash
#
# Tests for bin/check-screenshots.sh, run in a sample plugin with a readme and
# empty screenshot files.
#
# Usage: tests/test-check-screenshots.sh

set -euo pipefail

HERE="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

passed=0
failed=0
ok() { passed=$((passed + 1)); echo "ok    $1"; }
no() { failed=$((failed + 1)); echo "FAIL  $1"; }
show() { printf '%s\n' "$1" | sed 's/^/        /'; }

# plugin CAPTIONS FILE...: a fresh sample plugin with CAPTIONS numbered
# captions (or the literal list given, if CAPTIONS isn't a number) and the
# named files in .wordpress-org/.
plugin() {
  local captions="$1" i
  shift
  rm -rf "${work}/p"
  mkdir -p "${work}/p/bin" "${work}/p/.wordpress-org"
  cp -p "${HERE}/bin/check-screenshots.sh" "${work}/p/bin/"
  {
    echo "=== Sample ==="
    echo
    echo "== Screenshots =="
    echo
    if printf '%s' "$captions" | grep -qE '^[0-9]+$'; then
      i=1
      while [ "$i" -le "$captions" ]; do echo "${i}. Caption ${i}."; i=$((i + 1)); done
    else
      printf '%s\n' "$captions"
    fi
    echo
    echo "== Changelog =="
    echo
    echo "1. Not a caption."
  } > "${work}/p/readme.txt"
  for f in "$@"; do : > "${work}/p/.wordpress-org/${f}"; done
}

run() { "${work}/p/bin/check-screenshots.sh" 2>&1; }

passes() {
  local name="$1" out
  if out="$(run)"; then ok "$name"; else no "$name"; show "$out"; fi
}

fails() {
  local name="$1" pattern="$2" out
  if out="$(run)"; then
    no "$name (it passed)"; show "$out"
  elif printf '%s' "$out" | grep -qE -- "$pattern"; then
    ok "$name"
  else
    no "$name (no '${pattern}' in its output)"; show "$out"
  fi
}

plugin 3 screenshot-1.png screenshot-2.png screenshot-3.png banner-772x250.png
passes "three captions, three .png files"

plugin 4 screenshot-1.jpg screenshot-2.png screenshot-3.jpeg screenshot-4.gif
passes ".jpg, .jpeg and .gif count as screenshots"

plugin 2 screenshot-1.png screenshot-2.png screenshot-1-de.png screenshot-2-fr.jpg
passes "translated screenshots are left alone"

plugin 3 screenshot-1.png screenshot-3.png
fails "a gap in the files" "screenshot-2 missing"

plugin 2 screenshot-1.png screenshot-1.jpg screenshot-2.png
fails "two files for one number" "more than one file for screenshot 1"

plugin 2 screenshot-1.png screenshot-2.PNG
fails "an upper-case extension" "rename it screenshot-2.png"

plugin 2 screenshot-1.png screenshot-2.png screenshot-3.png
fails "more files than captions" "2 captions but .wordpress-org/ has 3"

plugin "$(printf '1. One.\n3. Three.')" screenshot-1.png screenshot-2.png
fails "captions numbered with a gap" "caption numbering: expected 2"

plugin 2
fails "no screenshots at all" "no screenshot-N"

plugin 2 screenshot-1.png screenshot-2.png
rm -f "${work}/p/readme.txt"
fails "no readme" "No readme.txt"

echo
echo "${passed} passed, ${failed} failed."
[ "$failed" -eq 0 ]
