#!/usr/bin/env bash
#
# Tests for bin/build-dist.sh, run in a sample plugin that is a git
# repository, checked out into a folder not named after the plugin.
#
# Usage: tests/test-build-dist.sh

set -euo pipefail

HERE="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
P="${work}/checkout"

passed=0
failed=0
ok() { passed=$((passed + 1)); echo "ok    $1"; }
no() { failed=$((failed + 1)); echo "FAIL  $1"; }
show() { printf '%s\n' "$1" | sed 's/^/        /'; }

git_() { git -C "$P" -c user.name=Test -c user.email=test@example.invalid -c commit.gpgsign=false "$@"; }
commit() { git_ add -A && git_ commit -q -m "${1:-change}"; }

# put FILE CONTENT: write a file of the sample plugin, creating its folder.
put() { mkdir -p "$(dirname "${P}/$1")"; printf '%s\n' "$2" > "${P}/$1"; }

GUARD="defined( 'ABSPATH' ) || exit;"

# settings JSON: composer.json's extra.shelterkit-dev object.
settings() {
  cat > "${P}/composer.json" <<EOF
{
  "name": "example/sample",
  "extra": { "shelterkit-dev": $1 }
}
EOF
}

DEFAULT_SETTINGS='{
    "block-versions": "plugin",
    "build-allow": [ "uninstall.php", "LICENSE", "assets", "blocks", "includes" ],
    "build-require": [ "uninstall.php", "LICENSE", "includes", "blocks" ]
  }'

# plugin: a fresh sample plugin, committed, whose build passes.
plugin() {
  rm -rf "${P:?}"
  mkdir -p "${P}/bin"
  cp -p "${HERE}/bin/build-dist.sh" "${P}/bin/"

  put sample.php "<?php
/**
 * Plugin Name: Sample
 * Version:     1.2.3
 */

${GUARD}"
  put readme.txt "=== Sample ===
Stable tag: 1.2.3"
  put uninstall.php "<?php
if ( ! defined( 'WP_UNINSTALL_PLUGIN' ) ) {
	exit;
}"
  put LICENSE "GPL"
  put includes/class-a.php "<?php
namespace Sample;

${GUARD}"
  put includes/class-b.php "<?php
if ( ! defined( \"ABSPATH\" ) ) {
	exit;
}"
  put blocks/a/block.json '{ "name": "sample/a", "version": "1.2.3" }'
  put blocks/a/render.php "<?php
${GUARD}"
  put blocks/shared/partial.php "<?php
${GUARD}"
  put assets/app.js "console.log( 'sample' );"
  put assets-src/app.ts "export {};"
  put tests/test-a.php "<?php // a test, never shipped"
  put CONTRIBUTING.md "How to contribute."
  put .github/workflows/ci.yml "on: [push]"
  put .gitignore "/node_modules/
/build/"
  put .distignore "# Development files
/.git
/.github
/bin
/tests
/assets-src
/node_modules

composer.json
.distignore
.gitignore
CONTRIBUTING.md   "
  settings "$DEFAULT_SETTINGS"
  # Untracked and ignored, as a dependency would be.
  put node_modules/x/index.js "module.exports = {};"

  git -C "$P" init -q
  commit "sample"
}

# run ARGS...: build from another directory; sets out and code.
run() {
  if out="$(cd / && "${P}/bin/build-dist.sh" "$@" 2>&1)"; then code=0; else code=$?; fi
}

# expect NAME CODE [TEXT]: the last run exited CODE and printed TEXT, a
# fixed string.
expect() {
  local name="$1" want="$2" text="${3:-}"
  if [ "$code" -ne "$want" ]; then
    no "${name} (exit ${code}, wanted ${want})"; show "$out"
  elif [ -n "$text" ] && ! printf '%s' "$out" | grep -qF -- "$text"; then
    no "${name} (no '${text}' in its output)"; show "$out"
  else
    ok "$name"
  fi
}

built() { (cd "${P}/build/sample" && find . -type f | sed 's#^\./##' | LC_ALL=C sort | tr '\n' ' '); }

echo "# a build that passes"

plugin
run
expect "a good plugin builds" 0 "Built build/sample (10 files"
if [ "$(printf '%s\n' "$out" | tail -1)" = "1.2.3" ]; then ok "the last line is the version"; else no "the last line is the version"; show "$out"; fi
want="LICENSE assets/app.js blocks/a/block.json blocks/a/render.php blocks/shared/partial.php includes/class-a.php includes/class-b.php readme.txt sample.php uninstall.php "
got="$(built)"
if [ "$got" = "$want" ]; then ok "it ships exactly the runtime files"; else no "it ships exactly the runtime files"; show "got:  $got"; show "want: $want"; fi
if [ ! -e "${P}/build/sample/node_modules" ]; then ok "an ignored, untracked folder stays out"; else no "an ignored, untracked folder stays out"; fi
if [ ! -e "${P}/build/sample-1.2.3.zip" ]; then ok "no zip without --zip"; else no "no zip without --zip"; fi

run --zip
expect "--zip packages the build" 0 "Packaged build/sample-1.2.3.zip"
if [ "$(unzip -Z1 "${P}/build/sample-1.2.3.zip" | cut -d/ -f1 | sort -u)" = "sample" ]; then
  ok "the zip holds one sample/ folder"
else
  no "the zip holds one sample/ folder"; show "$(unzip -Z1 "${P}/build/sample-1.2.3.zip")"
fi
if [ "$(unzip -Z1 "${P}/build/sample-1.2.3.zip" | grep -vc '/$')" -eq "$(printf '%s' "$want" | wc -w | tr -d ' ')" ]; then
  ok "the zip holds the same files as the folder"
else
  no "the zip holds the same files as the folder"
fi

run
expect "a second build replaces the first, and never copies build/ into itself" 0 "Built build/sample"
if [ ! -e "${P}/build/sample/build" ]; then ok "build/ is not inside the build"; else no "build/ is not inside the build"; fi

put includes/.DS_Store "x"
run
expect "a .DS_Store is left out, not reported as untracked" 0 "Built build/sample"
rm -f "${P}/includes/.DS_Store"

plugin
settings '{ "block-versions": "plugin", "build-allow": [ "uninstall.php", "LICENSE", "assets", "blocks", "includes" ] }'
commit
run
expect "build-require is optional" 0 "Built build/sample"

plugin
perl -0777 -pi -e 's/ \* Version:     1\.2\.3\n \*\//\n * Version: 1.2.3 *\//' "${P}/sample.php"
commit
run
expect "a Version header that ends the comment on its line" 0 "1.2.3"
if [ "$(printf '%s\n' "$out" | tail -1)" = "1.2.3" ]; then ok "... reads as 1.2.3"; else no "... reads as 1.2.3"; show "$out"; fi

plugin
rm -rf "${work}/plain"; cp -R "$P" "${work}/plain"; rm -rf "${work}/plain/.git"
if out="$("${work}/plain/bin/build-dist.sh" 2>&1)"; then code=0; else code=$?; fi
expect "outside a git work tree it builds, and says it skipped the untracked check" 0 "untracked-file check is skipped"

echo
echo "# builds that fail"

plugin
put includes/draft.php "<?php
${GUARD}"
run
expect "an untracked file nested in a shipped folder" 1 "UNTRACKED  1 file(s)"
expect "... is named" 1 "includes/draft.php"

plugin
for i in 1 2 3 4 5 6 7 8 9 10 11 12; do put "assets/draft-${i}.js" "x"; done
run
expect "more than ten untracked files are summarised" 1 "... and 2 more"

plugin
put NOTES.md "Notes."
commit
run
expect "a tracked top-level file that isn't on build-allow" 1 "NOT ALLOWED  NOTES.md"

plugin
put includes/class-c.php "<?php
namespace Sample;
class C {}"
commit
run
expect "a PHP file without a direct-access guard" 1 "UNGUARDED  includes/class-c.php"

plugin
printf '/includes\n' >> "${P}/.distignore"
commit
run
expect "a required folder that .distignore leaves out" 1 "MISSING  includes"

plugin
printf 'readme.txt\n' >> "${P}/.distignore"
commit
run
expect "readme.txt is always required" 1 "MISSING  readme.txt"

plugin
printf 'block.json\n' >> "${P}/.distignore"
commit
run
expect "a block.json that .distignore leaves out" 1 "MISSING  blocks/a/block.json"

plugin
put NOTES.md "Notes."
put includes/class-c.php "<?php class C {}"
commit
put includes/draft.php "<?php
${GUARD}"
run
expect "every problem is reported in one run: untracked" 1 "UNTRACKED"
expect "every problem is reported in one run: not allowed" 1 "NOT ALLOWED  NOTES.md"
expect "every problem is reported in one run: unguarded" 1 "UNGUARDED  includes/class-c.php"

echo
echo "# arguments and settings"

plugin
run --zip-it
expect "an unknown argument" 2 "unknown argument '--zip-it'"

plugin; rm "${P}/.distignore"
run
expect "no .distignore" 2 "there is no .distignore"

plugin; perl -pi -e 's/Plugin Name:/Name:/' "${P}/sample.php"
run
expect "no Plugin Name header" 2 "has a Plugin Name header"

plugin; cp "${P}/sample.php" "${P}/sample-copy.php"
run
expect "two Plugin Name headers" 2 "more than one file has a Plugin Name header"

plugin; perl -pi -e 's/^ \* Version:.*\n//' "${P}/sample.php"
run
expect "no Version header" 2 "has no Version header"

plugin; settings '{ "block-versions": "plugin" }'
run
expect "build-allow missing" 2 "set extra.shelterkit-dev.build-allow"

plugin; settings '{ "build-allow": "includes" }'
run
expect "build-allow that isn't a list" 2 "build-allow must be a list of top-level names"

plugin; settings '{ "build-allow": [ "includes/core" ] }'
run
expect "build-allow with a nested path" 2 "build-allow must be a list of top-level names"

plugin; settings '{ "build-allow": [ "includes" ], "build-require": [ "../outside" ] }'
run
expect "build-require that leaves the plugin" 2 "build-require must be a list of relative paths"

plugin; settings '{ "build-allow": [ "includes" ], "build-ship": [ "x" ] }'
run
expect "an unknown setting" 2 "unknown setting extra.shelterkit-dev.build-ship"

plugin; printf '{ not json' > "${P}/composer.json"
run
expect "composer.json that isn't JSON" 2 "composer.json is missing or is not valid JSON"

# Both scripts reject settings they don't know, so each must know all of them.
known() { grep -oE "array\( ['\"]block-versions['\"][^)]*\)" "$1" | head -1 | tr -d "'\" "; }
if [ -n "$(known "${HERE}/bin/build-dist.sh")" ] && [ "$(known "${HERE}/bin/build-dist.sh")" = "$(known "${HERE}/bin/versions.php")" ]; then
  ok "build-dist.sh and versions.php know the same settings"
else
  no "build-dist.sh and versions.php know the same settings"
  show "build-dist.sh: $(known "${HERE}/bin/build-dist.sh")"
  show "versions.php:  $(known "${HERE}/bin/versions.php")"
fi

echo
echo "${passed} passed, ${failed} failed."
[ "$failed" -eq 0 ]
