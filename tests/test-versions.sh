#!/usr/bin/env bash
#
# Tests for bin/versions.php, run in a sample plugin that records its version
# in every place the script knows about.
#
# Usage: tests/test-versions.sh

set -euo pipefail

HERE="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
P="${work}/sample"

passed=0
failed=0
ok() { passed=$((passed + 1)); echo "ok    $1"; }
no() { failed=$((failed + 1)); echo "FAIL  $1"; }
show() { printf '%s\n' "$1" | sed 's/^/        /'; }

# edit FILE PERL: change a file of the sample plugin in place, the whole file
# at once, so PERL can span lines.
edit() { perl -0777 -pi -e "$2" "${P}/$1"; }

# plugin [SETTINGS]: a fresh sample plugin at 1.1.0 in which everything
# agrees. SETTINGS is composer.json's extra.shelterkit-dev object.
plugin() {
  local default='{ "block-versions": "plugin" }'
  local settings="${1:-$default}"
  rm -rf "${P:?}"
  mkdir -p "${P}/bin" "${P}/blocks/a" "${P}/blocks/b" "${P}/languages" \
    "${P}/.wordpress-org/blueprints" "${P}/.github/workflows" "${P}/node_modules/x"
  cp -p "${HERE}/bin/versions.php" "${P}/bin/"

  cat > "${P}/sample.php" <<'EOF'
<?php
/**
 * Plugin Name:       Sample
 * Description:       A sample plugin.
 * Version:           1.1.0
 * Requires at least: 6.9
 * Requires PHP:      8.1
 * License:           GPL-2.0-or-later
 */

define( 'SAMPLE_VERSION', '1.1.0' );
define( 'SAMPLE_DB_VERSION', 3 );
EOF

  printf '%s\n' '<?php' '// Runs on uninstall. No plugin header.' > "${P}/uninstall.php"

  cat > "${P}/readme.txt" <<'EOF'
=== Sample ===
Contributors: example
Requires at least: 6.9
Tested up to: 7.2
Requires PHP: 8.1
Stable tag: 1.1.0
License: GPLv2 or later

A sample plugin.

== Description ==

Stable tag: 9.9.9 here is prose, not the header.

== Changelog ==

= 1.1.0 =
* Something new.

= 1.0.0 =
* First release.

== Upgrade Notice ==

= 1.1.0 =
Upgrade for something new.
EOF

  cat > "${P}/CHANGELOG.md" <<'EOF'
# Changelog

## [Unreleased]

### Added

- Something newer.

## [1.1.0] - 2026-11-01

### Added

- Something new.

## [1.0.0] - 2026-10-01

- First release.

[Unreleased]: https://github.com/example/sample/compare/v1.1.0...HEAD
[1.1.0]: https://github.com/example/sample/compare/v1.0.0...v1.1.0
[1.0.0]: https://github.com/example/sample/releases/tag/v1.0.0
EOF

  cat > "${P}/package.json" <<'EOF'
{
  "name": "sample",
  "version": "1.1.0",
  "private": true,
  "devDependencies": {
    "x": "^1.0.0"
  }
}
EOF

  cat > "${P}/package-lock.json" <<'EOF'
{
  "name": "sample",
  "version": "1.1.0",
  "lockfileVersion": 3,
  "requires": true,
  "packages": {
    "": {
      "name": "sample",
      "version": "1.1.0",
      "devDependencies": {
        "x": "^1.0.0"
      }
    },
    "node_modules/x": {
      "version": "1.0.0",
      "dev": true
    }
  }
}
EOF

  for b in a b; do
    cat > "${P}/blocks/${b}/block.json" <<EOF
{
	"\$schema": "https://schemas.wp.org/trunk/block.json",
	"apiVersion": 3,
	"name": "sample/${b}",
	"version": "1.1.0",
	"title": "${b}"
}
EOF
  done
  echo "<?php return array( 'dependencies' => array( 'wp-blocks' ), 'version' => SAMPLE_VERSION );" \
    > "${P}/blocks/a/editor.asset.php"
  # A dependency's build output: not the plugin's, so never checked.
  echo "<?php return array( 'dependencies' => array(), 'version' => 'abc123' );" \
    > "${P}/node_modules/x/index.asset.php"

  cat > "${P}/languages/sample.pot" <<'EOF'
# Copyright (C) 2026 Example
msgid ""
msgstr ""
"Project-Id-Version: Sample 1.1.0\n"
"Report-Msgid-Bugs-To: https://example.org/\n"
"MIME-Version: 1.0\n"
EOF

  cat > "${P}/.wordpress-org/blueprints/blueprint.json" <<'EOF'
{
  "landingPage": "/wp-admin/",
  "steps": [
    {
      "step": "installPlugin",
      "pluginData": {
        "resource": "git:directory",
        "url": "https://github.com/example/sample",
        "ref": "v1.1.0",
        "refType": "tag",
        "path": "/"
      }
    }
  ]
}
EOF

  cat > "${P}/composer.json" <<EOF
{
  "name": "example/sample",
  "require": { "php": ">=8.1" },
  "config": { "platform": { "php": "8.1.0" } },
  "extra": { "shelterkit-dev": ${settings} }
}
EOF

  # Every way the plugins write the WordPress versions they test.
  cat > "${P}/.github/workflows/ci.yml" <<'EOF'
name: CI
on: [push]
jobs:
  tests:
    runs-on: ubuntu-latest
    strategy:
      matrix:
        wp: [ '6.9', '7.1' ]
        include:
          - { php: '8.4', wp: '7.2' }
    # wp: '5.0' was dropped, and a comment doesn't count.
    steps:
      - run: echo
  middle:
    runs-on: ubuntu-latest
    env:
      wp: "7.1"
    steps:
      - run: echo
  plugin-check:
    runs-on: ubuntu-latest
    steps:
      - uses: wordpress/plugin-check-action@v1
        with:
          wp-version: '7.2'
EOF
  printf '%s\n' 'on: [schedule]' 'jobs:' '  nightly:' '    env:' '      wp: 7.2' \
    > "${P}/.github/workflows/nightly.yaml"
}

# run ARGS...: run the script with every PHP warning shown; sets out and code.
run() {
  if out="$(php -d error_reporting=-1 -d display_errors=1 "${P}/bin/versions.php" "$@" 2>&1)"; then
    code=0
  else
    code=$?
  fi
}

# expect NAME CODE [TEXT]: the last run exited CODE, printed TEXT (a fixed
# string), and PHP printed no warning.
expect() {
  local name="$1" want="$2" text="${3:-}"
  if [ "$code" -ne "$want" ]; then
    no "${name} (exit ${code}, wanted ${want})"; show "$out"
  elif printf '%s' "$out" | grep -qE '(Deprecated|Warning|Notice|Fatal error):'; then
    no "${name} (PHP printed a warning)"; show "$out"
  elif [ -n "$text" ] && ! printf '%s' "$out" | grep -qF -- "$text"; then
    no "${name} (no '${text}' in its output)"; show "$out"
  else
    ok "$name"
  fi
}

# has / lacks NAME FILE TEXT: a file of the sample plugin does or doesn't
# contain TEXT, a fixed string.
has() {
  if grep -qF -- "$3" "${P}/$2"; then ok "$1"; else no "$1 (no '$3' in $2)"; show "$(cat "${P}/$2")"; fi
}
lacks() {
  if grep -qF -- "$3" "${P}/$2"; then no "$1 ('$3' is in $2)"; show "$(cat "${P}/$2")"; else ok "$1"; fi
}

snapshot() { (cd "$P" && find . -type f | LC_ALL=C sort | while read -r f; do cksum "$f"; done); }

echo "# check: a consistent plugin"

plugin
run check
expect "a consistent plugin passes" 0 "All version metadata is consistent."
expect "the constant is found without settings; the integer SAMPLE_DB_VERSION is ignored" 0 "SAMPLE_VERSION says 1.1.0"
expect "every block.json is checked" 0 "every block.json (2) says 1.1.0"
expect "the blueprint's release tag is checked" 0 "ref for / says 1.1.0"
expect "the .pot is checked" 0 "languages/sample.pot's Project-Id-Version says 1.1.0"
expect "package-lock.json's root package is checked" 0 "package-lock.json's packages[\"\"] says 1.1.0"
expect "CHANGELOG.md's link reference is checked" 0 "CHANGELOG.md has a link reference for 1.1.0"
expect "a .asset.php under node_modules is skipped" 0 "no *.asset.php hard-codes a version (1 checked)"
expect "a commented-out wp: line doesn't count" 0 "CI tests WordPress 6.9, 'Requires at least'"
expect "Plugin Check's wp-version is checked" 0 "Plugin Check runs on WordPress 7.2, 'Tested up to'"

run check v1.1.0
expect "the matching release tag passes" 0 "the release tag v1.1.0 matches"

if out="$("${P}/bin/versions.php" check 2>&1)"; then code=0; else code=$?; fi
expect "it runs through its shebang" 0 "All version metadata is consistent."

edit sample.php 's/Requires at least: 6\.9/Requires at least: 6.9.0/'
run check
expect "Requires at least 6.9.0 is the same as 6.9" 0 "'Requires at least' agrees"

plugin
edit sample.php "s/define\( 'SAMPLE_VERSION', '1\.1\.0' \)/define( \"SAMPLE_VERSION\", \"1.1.0\" )/"
run check
expect "a constant in double quotes is found" 0 "SAMPLE_VERSION says 1.1.0"

plugin '{ "block-versions": "own" }'
edit blocks/b/block.json 's/"1\.1\.0"/"2.0.0"/'
run check
expect "block-versions own leaves block.json alone" 0 "block-versions: own"

echo
echo "# check: each place that can drift"

plugin
run check v1.2.0
expect "a release tag that doesn't match fails" 1 "the release tag is v1.2.0, but the plugin header says 1.1.0"

plugin; edit sample.php "s/'SAMPLE_VERSION', '1\.1\.0'/'SAMPLE_VERSION', '1.0.9'/"
run check
expect "the constant" 1 "SAMPLE_VERSION says 1.0.9, but the plugin header says 1.1.0"
expect "a failure suggests set" 1 "run bin/versions.php set X.Y.Z"

plugin; edit readme.txt 's/^Stable tag: 1\.1\.0/Stable tag: 1.0.9/m'
run check
expect "the Stable tag" 1 "readme.txt's Stable tag says 1.0.9"

plugin; edit package.json 's/"1\.1\.0"/"1.0.9"/'
run check
expect "package.json" 1 "package.json says 1.0.9"

plugin; edit package-lock.json 's/("": \{\s*"name": "sample",\s*"version": )"1\.1\.0"/\1"1.0.9"/'
run check
expect "package-lock.json's root package" 1 "package-lock.json's packages[\"\"] says 1.0.9"

plugin; edit blocks/b/block.json 's/"1\.1\.0"/"1.0.9"/'
run check
expect "a block.json" 1 "blocks/b/block.json says 1.0.9"

plugin; edit .wordpress-org/blueprints/blueprint.json 's/"v1\.1\.0"/"v1.0.9"/'
run check
expect "the blueprint's release tag" 1 "ref for / says 1.0.9"

plugin; edit .wordpress-org/blueprints/blueprint.json 's/"v1\.1\.0"/"main"/; s/"tag"/"branch"/'
run check
expect "a blueprint that installs a branch" 1 "must be a release tag"

plugin; edit languages/sample.pot 's/Sample 1\.1\.0/Sample 1.0.9/'
run check
expect "the .pot" 1 "Project-Id-Version says 1.0.9"

plugin; edit CHANGELOG.md 's/^## \[1\.1\.0\] - 2026-11-01$/## [1.0.9] - 2026-11-01/m'
run check
expect "CHANGELOG.md's newest heading" 1 "CHANGELOG.md's newest release heading says 1.0.9"

plugin; edit CHANGELOG.md 's/^\[1\.1\.0\]: .*\n//m'
run check
expect "CHANGELOG.md's missing link reference" 1 "keeps link references, but has none for [1.1.0]"

plugin; edit readme.txt 's/== Changelog ==\n\n= 1\.1\.0 =\n\* Something new\.\n\n//'
run check
expect "readme.txt's changelog; the Upgrade Notice's section doesn't count" 1 "readme.txt's changelog has no \"= 1.1.0 =\" section"

plugin; echo "<?php return array( 'dependencies' => array(), 'version' => '1.1.0' );" > "${P}/blocks/b/view.asset.php"
run check
expect "a .asset.php with a literal version" 1 "blocks/b/view.asset.php hard-codes its 'version'"

plugin; edit sample.php 's/Version:           1\.1\.0/Version:           1.1/'
run check
expect "a Version header that isn't X.Y.Z" 1 "Version header must look like 1.2.0, not '1.1'"

plugin; rm "${P}/readme.txt"
run check
expect "no readme.txt" 1 "there is no readme.txt"

echo
echo "# check: requirements"

plugin; edit sample.php 's/Requires at least: 6\.9/Requires at least: 7.0/'
run check
expect "Requires at least differs" 1 "'Requires at least': the plugin header says 7.0, readme.txt says 6.9"

plugin; edit readme.txt 's/^Requires PHP: 8\.1\n//m'
run check
expect "Requires PHP missing from readme.txt" 1 "'Requires PHP' must be in both the plugin header (8.1) and readme.txt (missing)"

plugin; edit composer.json 's/">=8\.1"/">=8.2"/'
run check
expect "composer.json's PHP constraint" 1 "composer.json requires PHP >=8.2, but 'Requires PHP' is 8.1"

plugin; edit composer.json 's/"8\.1\.0"/"8.2.0"/'
run check
expect "composer.json's platform PHP" 1 "composer.json's platform PHP is 8.2.0, but 'Requires PHP' is 8.1"

plugin; edit sample.php 's/Requires at least: 6\.9/Requires at least: 7.0/'; edit readme.txt 's/Requires at least: 6\.9/Requires at least: 7.0/'
run check
expect "CI's lowest WordPress is below Requires at least" 1 "CI's lowest WordPress is 6.9, but 'Requires at least' is 7.0"

plugin; edit readme.txt 's/Tested up to: 7\.2/Tested up to: 7.3/'
run check
expect "CI's highest WordPress is below Tested up to" 1 "CI's highest WordPress is 7.2, but 'Tested up to' is 7.3"
expect "Plugin Check runs below Tested up to" 1 "Plugin Check runs on WordPress 7.2, but 'Tested up to' is 7.3"

# caller VERSIONS: the sample plugin's only workflow calls ci-plugin.yml, which
# takes its WordPress versions as one JSON input and derives Plugin Check's.
caller() {
  rm -f "${P}/.github/workflows/"*
  cat > "${P}/.github/workflows/ci.yml" <<EOF
name: CI
on: [push]
jobs:
  shared:
    uses: jwincek/shelterkit-dev/.github/workflows/ci-plugin.yml@v1.4.0
    with:
      slug: sample
      wp-versions: '$1'
EOF
}

plugin; caller '["7.2", "6.9", "7.1"]'
run check
expect "ci-plugin.yml's wp-versions: the lowest is checked, in any order" 0 "CI tests WordPress 6.9, 'Requires at least'"
expect "ci-plugin.yml's wp-versions: the highest is checked" 0 "CI tests WordPress 7.2, 'Tested up to'"
if printf '%s' "$out" | grep -qF "Plugin Check runs"; then
  no "ci-plugin.yml's wp-versions isn't read as Plugin Check's wp-version"; show "$out"
else
  ok "ci-plugin.yml's wp-versions isn't read as Plugin Check's wp-version"
fi

plugin; caller '["7.0", "7.2"]'
run check
expect "ci-plugin.yml's wp-versions above Requires at least" 1 "CI's lowest WordPress is 7.0, but 'Requires at least' is 6.9"

plugin; caller '["6.9", "7.1"]'
run check
expect "ci-plugin.yml's wp-versions below Tested up to" 1 "CI's highest WordPress is 7.1, but 'Tested up to' is 7.2"

echo
echo "# settings and arguments"

plugin '{}'
run check
expect "block.json files without block-versions" 2 "set extra.shelterkit-dev.block-versions"

plugin '{ "block-versions": "yes" }'
run check
expect "a block-versions that isn't plugin or own" 2 "must be \"plugin\" or \"own\""

plugin '{ "block-versions": "plugin", "blocks": "plugin" }'
run check
expect "an unknown setting" 2 "unknown setting extra.shelterkit-dev.blocks"

plugin; echo "define( 'SAMPLE_API_VERSION', '2' );" >> "${P}/sample.php"
run check
expect "two string constants ending in _VERSION" 2 "defines SAMPLE_VERSION, SAMPLE_API_VERSION"

plugin '{ "block-versions": "plugin", "version-constant": "SAMPLE_VERSION" }'
echo "define( 'SAMPLE_API_VERSION', '2' );" >> "${P}/sample.php"
run check
expect "version-constant picks one" 0 "SAMPLE_VERSION says 1.1.0"

plugin '{ "block-versions": "plugin", "build-allow": [ "includes" ], "build-require": [ "includes" ] }'
run check
expect "bin/build-dist.sh's settings are accepted" 0 "All version metadata is consistent."

plugin '{ "block-versions": "plugin", "version-constant": "SAMPLE_PLUGIN_VERSION" }'
run check
expect "a version-constant the file doesn't define" 2 "defines no string constant SAMPLE_PLUGIN_VERSION"

plugin; edit sample.php 's/Plugin Name:/Name:/'
run check
expect "no Plugin Name header" 2 "has a Plugin Name header"

plugin; cp "${P}/sample.php" "${P}/sample-copy.php"
run check
expect "two Plugin Name headers" 2 "more than one file has a Plugin Name header"

plugin
run
expect "no command" 2 "usage:"
run check 1.2.0
expect "a tag without its v" 2 "must look like v1.2.0"
run check --date=2026-12-20
expect "--date with check" 2 "go with set"
run check --dry-run
expect "--dry-run with check" 2 "go with set"
run set
expect "set without a version" 2 "set needs a version"
run set 1.2
expect "a version that isn't X.Y.Z" 2 "must look like 1.2.0, not '1.2'"
run set 1.2.0 --date=2027-1-5
expect "a --date that isn't YYYY-MM-DD" 2 "--date wants YYYY-MM-DD"
run set 1.2.0 extra
expect "an extra argument" 2 "unexpected argument 'extra'"

echo
echo "# set"

plugin
before="$(snapshot)"
run set 1.2.0 --dry-run
expect "--dry-run says what it would change" 0 "Would set 1.2.0 in:"
if [ "$(snapshot)" = "$before" ]; then ok "--dry-run changes nothing"; else no "--dry-run changes nothing"; fi

plugin
rm -rf "${work}/before"; cp -R "$P" "${work}/before"
run set 1.2.0 --date=2027-01-15
expect "set fails its check until readme.txt has a section" 1 "readme.txt: add a \"= 1.2.0 =\" section"
expect "set names the .pot as a step by hand" 1 "Regenerate the .pot"
has   "the header" sample.php " * Version:           1.2.0"
has   "the constant" sample.php "define( 'SAMPLE_VERSION', '1.2.0' );"
has   "not the integer constant" sample.php "define( 'SAMPLE_DB_VERSION', 3 );"
has   "the Stable tag" readme.txt "Stable tag: 1.2.0"
has   "not the Stable tag in the description" readme.txt "Stable tag: 9.9.9 here is prose"
has   "package.json" package.json '"version": "1.2.0"'
has   "package-lock.json keeps its dependency's version" package-lock.json '"version": "1.0.0"'
if [ "$(grep -c '"version": "1.2.0"' "${P}/package-lock.json")" -eq 2 ]; then
  ok "package-lock.json, in both places"
else
  no "package-lock.json, in both places"; show "$(cat "${P}/package-lock.json")"
fi
has   "block a" blocks/a/block.json '"version": "1.2.0"'
has   "block b" blocks/b/block.json '"version": "1.2.0"'
has   "not apiVersion" blocks/a/block.json '"apiVersion": 3'
has   "the blueprint" .wordpress-org/blueprints/blueprint.json '"ref": "v1.2.0"'
has   "the .pot" languages/sample.pot '"Project-Id-Version: Sample 1.2.0\n"'
has   "the .pot's MIME-Version is left alone" languages/sample.pot '"MIME-Version: 1.0\n"'
has   "the changelog heading" CHANGELOG.md "## [1.2.0] - 2027-01-15"
lacks "no Unreleased heading is left" CHANGELOG.md "## [Unreleased]"
has   "the Unreleased link" CHANGELOG.md "[Unreleased]: https://github.com/example/sample/compare/v1.2.0...HEAD"
has   "a link for the release" CHANGELOG.md "[1.2.0]: https://github.com/example/sample/compare/v1.1.0...v1.2.0"
changed="$(diff -r "${work}/before" "$P" | grep -c '^> ' || true)"
if [ "$changed" -eq 13 ]; then
  ok "set changes 13 lines and nothing else"
else
  no "set changes 13 lines and nothing else (it changed ${changed})"; show "$(diff -r "${work}/before" "$P" || true)"
fi

edit readme.txt 's/== Changelog ==\n\n/== Changelog ==\n\n= 1.2.0 =\n* Something newer.\n\n/'
run check v1.2.0
expect "after set and a readme section, check passes" 0 "All version metadata is consistent."
run set 1.2.0
expect "set again changes nothing" 0 "Everything already says 1.2.0."
run set 1.1.5
expect "a lower version is refused" 2 "1.1.5 is lower than the current version, 1.2.0"

plugin; edit CHANGELOG.md 's/## \[Unreleased\]\n.*?(?=## \[1\.1\.0\])//s'
run set 1.2.0
expect "no Unreleased section to make the release from" 1 "has no \"## [Unreleased]\" section to make 1.2.0 from"

plugin; edit CHANGELOG.md 's/^\[.*\n//mg'
edit readme.txt 's/== Changelog ==\n\n/== Changelog ==\n\n= 1.2.0 =\n* Something newer.\n\n/'
run set 1.2.0 --date=2027-01-15
expect "a changelog without link references" 0 "All version metadata is consistent."
lacks "set adds no link references" CHANGELOG.md "[1.2.0]:"

plugin '{ "block-versions": "own" }'
run set 1.2.0
has "block-versions own: set leaves block.json alone" blocks/a/block.json '"version": "1.1.0"'

echo
echo "${passed} passed, ${failed} failed."
[ "$failed" -eq 0 ]
