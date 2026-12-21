#!/usr/bin/env bash
#
# Build what a ShelterKit plugin ships: build/<slug>/, and with --zip the zip
# WordPress installs. Plugin Check and the WordPress.org deploy use this
# folder, so check the build, never the repository.
#
# Shared by the ShelterKit plugins. The canonical copy lives in
# https://github.com/jwincek/shelterkit-dev; plugins carry the copy from the
# release their workflows pin, unchanged. Change it there.
#
# Usage:
#   bin/build-dist.sh          # build build/<slug>/
#   bin/build-dist.sh --zip    # ... and build/<slug>-<version>.zip
#
# The last line printed is the version, so CI can read it with tail -1.
#
# .distignore says what stays out. Then the build must pass these checks,
# which catch what .distignore misses:
#   - every file in it is tracked by git (skipped outside a git work tree);
#   - every top-level entry is on the plugin's allowlist;
#   - every PHP file refuses direct requests (defined( 'ABSPATH' ), or
#     defined( 'WP_UNINSTALL_PLUGIN' ) in uninstall.php);
#   - every path the plugin requires is there;
#   - every block.json in blocks/ is there.
#
# Settings, in composer.json under "extra": { "shelterkit-dev": { ... } }:
#   "build-allow": top-level files and folders the build may hold, besides
#       the main file and readme.txt. Required.
#   "build-require": paths the build must hold, besides the main file and
#       readme.txt, such as "includes" or "languages/<slug>.pot". Optional.
#
# Needs bash, git, rsync, PHP (to read composer.json) and, for --zip, zip.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

die() { echo "build-dist: $*" >&2; exit 2; }

make_zip=0
for arg in "$@"; do
  case "$arg" in
    --zip) make_zip=1 ;;
    *) die "unknown argument '${arg}'. Usage: bin/build-dist.sh [--zip]" ;;
  esac
done

# The main file is the one with a Plugin Name header, never the directory's
# name: CI checks out into a folder named after the repository.
main=""
for candidate in "$ROOT"/*.php; do
  [ -f "$candidate" ] || continue
  if head -c 8192 "$candidate" | grep -qiE '^[[:space:]/*#@]*Plugin Name:[[:space:]]*[^[:space:]]'; then
    [ -z "$main" ] || die "more than one file has a Plugin Name header."
    main="$candidate"
  fi
done
[ -n "$main" ] || die "no PHP file in ${ROOT} has a Plugin Name header."

SLUG="$(basename "$main" .php)"
VERSION="$(head -c 8192 "$main" | grep -m1 -iE '^[[:space:]/*#@]*Version:' \
  | sed -E -e 's/^[[:space:]/*#@]*[Vv]ersion:[[:space:]]*//' -e 's#\*/.*$##' | tr -d '[:space:]' || true)"
[ -n "$VERSION" ] || die "$(basename "$main") has no Version header."
[ -f "$ROOT/.distignore" ] || die "there is no .distignore, so nothing says what stays out of the build."

# The lists, from composer.json. Each line is "allow<TAB>name" or
# "require<TAB>path". The single quotes hold PHP, not shell.
# shellcheck disable=SC2016
settings="$(php -r '
  $json = json_decode( (string) @file_get_contents( $argv[1] ), true );
  if ( ! is_array( $json ) ) {
    fwrite( STDERR, "build-dist: composer.json is missing or is not valid JSON.\n" );
    exit( 2 );
  }
  $settings = $json["extra"]["shelterkit-dev"] ?? array();
  $known    = array( "block-versions", "version-constant", "build-allow", "build-require" );
  foreach ( is_array( $settings ) ? array_keys( $settings ) : array() as $key ) {
    if ( ! in_array( $key, $known, true ) ) {
      fwrite( STDERR, "build-dist: unknown setting extra.shelterkit-dev.{$key} in composer.json.\n" );
      exit( 2 );
    }
  }
  if ( ! isset( $settings["build-allow"] ) ) {
    fwrite( STDERR, "build-dist: set extra.shelterkit-dev.build-allow in composer.json to the top-level files and folders the build may hold, besides the main file and readme.txt.\n" );
    exit( 2 );
  }
  foreach ( array( "build-allow" => "allow", "build-require" => "require" ) as $key => $kind ) {
    $list = $settings[ $key ] ?? array();
    foreach ( is_array( $list ) && array_is_list( $list ) ? $list : array( null ) as $item ) {
      $bad = ! is_string( $item ) || "" === $item || preg_match( "/[\\n\\r\\t]|^\\/|(^|\\/)\\.\\.?(\\/|$)/", $item )
        || ( "allow" === $kind && str_contains( $item, "/" ) );
      if ( $bad ) {
        fwrite( STDERR, "build-dist: extra.shelterkit-dev.{$key} must be a list of " . ( "allow" === $kind ? "top-level names" : "relative paths" ) . ".\n" );
        exit( 2 );
      }
      echo $kind, "\t", rtrim( $item, "/" ), "\n";
    }
  }
' "$ROOT/composer.json")" || exit 2

allowed=" ${SLUG}.php readme.txt "
required="${SLUG}.php
readme.txt"
while IFS=$'\t' read -r kind item; do
  case "$kind" in
    allow) allowed="${allowed}${item} " ;;
    require) required="${required}
${item}" ;;
  esac
done <<< "$settings"

# --- build -------------------------------------------------------------------

BUILD_ROOT="$ROOT/build"
DEST="$BUILD_ROOT/$SLUG"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

grep -vE '^[[:space:]]*(#|$)' "$ROOT/.distignore" | sed -E 's/[[:space:]]+$//' > "$work/excludes" || true

rm -rf "$BUILD_ROOT"
mkdir -p "$DEST"
rsync -a --exclude-from="$work/excludes" --exclude=/build/ --exclude=.DS_Store "$ROOT/" "$DEST/"

# --- checks --------------------------------------------------------------------

fail=0
problem() { echo "  $1" >&2; fail=1; }

# Every file the plugin ships is committed, so "tracked by git" holds for
# paths nobody has thought of yet, which no list can. It caught eleven
# megabytes of untracked drafts that .distignore had never heard of.
(cd "$DEST" && find . -type f | sed 's#^\./##' | LC_ALL=C sort) > "$work/built"
if git -C "$ROOT" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  git -C "$ROOT" -c core.quotePath=false ls-files | LC_ALL=C sort > "$work/tracked"
  LC_ALL=C comm -23 "$work/built" "$work/tracked" > "$work/untracked"
  count="$(wc -l < "$work/untracked" | tr -d ' ')"
  if [ "$count" -gt 0 ]; then
    problem "UNTRACKED  ${count} file(s) git doesn't track reached the build. Add them to .distignore, or commit them if they ship:"
    head -10 "$work/untracked" | sed 's/^/               /' >&2
    [ "$count" -le 10 ] || echo "               ... and $((count - 10)) more" >&2
  fi
else
  echo "Warning: ${ROOT} is not a git work tree, so the untracked-file check is skipped." >&2
fi

# A tracked file nobody added to .distignore passes the check above: that is
# how a CONTRIBUTING.md and an assets-src/ once shipped. So the top level is
# an allowlist, and something new there has to be a decision.
while IFS= read -r name; do
  case "$allowed" in
    *" ${name} "*) ;;
    *) problem "NOT ALLOWED  ${name}: add it to .distignore, or to build-allow in composer.json if it ships." ;;
  esac
done < <(find "$DEST" -mindepth 1 -maxdepth 1 | sed 's#.*/##' | LC_ALL=C sort)

# Plugin Check flags only files with code at the top level, so a file that
# only declares a class passes it unguarded. WordPress.org's review asks for
# the guard in every file. uninstall.php may check WP_UNINSTALL_PLUGIN, the
# stronger test there.
while IFS= read -r file; do
  grep -qE "defined\([[:space:]]*['\"](ABSPATH|WP_UNINSTALL_PLUGIN)['\"][[:space:]]*\)" "$DEST/$file" \
    || problem "UNGUARDED  ${file}: add  defined( 'ABSPATH' ) || exit;  after any namespace line."
done < <(grep -E '\.php$' "$work/built" || true)

# A .distignore pattern a little too broad ships a plugin that fatals.
while IFS= read -r path; do
  [ -e "$DEST/$path" ] || problem "MISSING  ${path}"
done <<< "$required"

# WordPress registers blocks by their block.json, so a missing one makes the
# block vanish from the editor without an error.
if [ -d "$ROOT/blocks" ]; then
  while IFS= read -r block; do
    [ -f "$DEST/$block" ] || problem "MISSING  ${block}"
  done < <(cd "$ROOT" && find blocks -name block.json -not -path '*/node_modules/*' | LC_ALL=C sort)
fi

if [ "$fail" -ne 0 ]; then
  echo "The build in ${DEST} failed the checks above." >&2
  exit 1
fi

echo "Built build/${SLUG} ($(wc -l < "$work/built" | tr -d ' ') files, $(du -sh "$DEST" | cut -f1 | tr -d '[:space:]'))"

if [ "$make_zip" -eq 1 ]; then
  # From build/, so the zip holds one <slug>/ folder, as WordPress expects.
  (cd "$BUILD_ROOT" && zip -rqX "${SLUG}-${VERSION}.zip" "$SLUG")
  echo "Packaged build/${SLUG}-${VERSION}.zip"
fi

echo "$VERSION"
