#!/usr/bin/env bash
#
# Shared by the ShelterKit plugins. The canonical copy lives in
# https://github.com/jwincek/shelterkit-dev; plugins carry the copy from the
# release their workflows pin, unchanged. Change it there.
#
# Copy shelterkit-dev's shared scripts into this plugin, or check the copies.
#
# shelterkit-dev's bin/ holds exactly the scripts the plugins share. A plugin
# carries each of them in its own bin/, byte for byte and with the same
# executable bit, so they run on a laptop and in any CI job with nothing to
# install. The plugin's own scripts sit beside them and are never touched.
#
# The copies come from the release the plugin's workflows already pin
# (`uses: jwincek/shelterkit-dev/.github/workflows/<file>@v1.1.0`), so a plugin
# never runs one release's workflows with another release's scripts. Every
# such pin must name the same release.
#
# Usage:
#   bin/sync-shelterkit-dev.sh v1.1.0   # copy release v1.1.0 and move every pin to it
#   bin/sync-shelterkit-dev.sh          # copy the release the pins name, e.g. after
#                                       # Dependabot has moved them
#   bin/sync-shelterkit-dev.sh --check  # fail unless the copies are exactly that release's
#
# A full commit SHA works in place of a release, to try a shelterkit-dev pull
# request from a plugin's pull request before it is tagged.
#
# Every shared script carries the notice at the top of this one, and that
# notice is what marks a file in bin/ as a copy. A copy the release no longer
# shares is deleted by a sync, and reported by --check. To keep such a script
# as the plugin's own, take the notice out.
#
# Environment:
#   SHELTERKIT_DEV_SOURCE  A local checkout of shelterkit-dev whose bin/ is used
#                          as it stands, for developing shelterkit-dev itself.
#                          The pins are neither read nor moved.
#   SHELTERKIT_DEV_REPO    The repository to fetch. Defaults to GitHub.
#
# A plugin's first copy: fetch this script from the release, then run it.
#   curl -fsSL -o bin/sync-shelterkit-dev.sh \
#     https://raw.githubusercontent.com/jwincek/shelterkit-dev/v1.1.0/bin/sync-shelterkit-dev.sh
#   chmod +x bin/sync-shelterkit-dev.sh
#   bin/sync-shelterkit-dev.sh v1.1.0

set -euo pipefail

REPO="${SHELTERKIT_DEV_REPO:-https://github.com/jwincek/shelterkit-dev.git}"
SOURCE="${SHELTERKIT_DEV_SOURCE:-}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SELF="sync-shelterkit-dev.sh"
# The second line of the shared notice, the same in every shared script.
NOTICE='https://github.com/jwincek/shelterkit-dev; plugins carry the copy from the'
PIN_RE='jwincek/shelterkit-dev/\.github/workflows/[A-Za-z0-9._-]+@'
REF_RE='^(v[0-9]+\.[0-9]+\.[0-9]+|[0-9a-f]{40})$'

die() {
  echo "sync-shelterkit-dev: $*" >&2
  exit 1
}

# A list, one per line, as one line separated by spaces.
join() { printf '%s' "$1" | tr '\n' ' ' | sed 's/ *$//'; }

# "x" if a file is executable, "-" if not.
x_of() { if [ -x "$1" ]; then echo x; else echo -; fi; }

check=0
want=""
named=""
[ $# -le 1 ] || die "too many arguments."
case "${1:-}" in
  --check) check=1 ;;
  "") ;;
  *)
    printf '%s' "$1" | grep -qE "$REF_RE" \
      || die "unknown argument '$1'. Pass a release such as v1.1.0, a full commit SHA, or --check."
    want="$1"
    named="$1"
    ;;
esac
[ -z "$SOURCE" ] || [ -z "$want" ] || die "SHELTERKIT_DEV_SOURCE is set, so there is no release to name."

# --- the pins ----------------------------------------------------------------

workflows=()
for f in "${ROOT}"/.github/workflows/*.yml "${ROOT}"/.github/workflows/*.yaml; do
  if [ -f "$f" ]; then workflows+=("$f"); fi
done

# Every distinct ref the workflows pin shelterkit-dev to, one per line.
# Comment lines don't count.
pins() {
  [ "${#workflows[@]}" -gt 0 ] || return 0
  { grep -hE "$PIN_RE" "${workflows[@]}" || true; } \
    | { grep -vE '^[[:space:]]*#' || true; } \
    | { grep -oE "${PIN_RE}[^[:space:]\"'#]+" || true; } \
    | sed 's/.*@//' | sort -u
}

pinned="$(pins)"
pin_count="$(printf '%s' "$pinned" | grep -c . || true)"

if [ -z "$SOURCE" ]; then
  [ "$pin_count" -gt 0 ] || die "no workflow in .github/workflows uses a shelterkit-dev workflow, so nothing says which release to copy. Call one first: see shelterkit-dev's README."
  while IFS= read -r p; do
    printf '%s' "$p" | grep -qE "$REF_RE" \
      || die "a workflow pins shelterkit-dev to '${p}'. Pin a release such as v1.1.0, or a full commit SHA, never a branch."
  done <<< "$pinned"
  if [ -z "$want" ]; then
    [ "$pin_count" -eq 1 ] || die "the workflows pin different shelterkit-dev refs ($(join "$pinned")). Name the one to use, e.g. bin/sync-shelterkit-dev.sh v1.1.0."
    want="$pinned"
  fi
fi

# --- fetch -------------------------------------------------------------------

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

git init --quiet "${tmp}/repo"

# Fetch a release or commit into refs/sk/<ref>. Fetching the tag's ref, not
# clone --branch: a shallow clone of an annotated tag warns "is not a commit!".
fetch_ref() {
  local src="$1"
  case "$1" in v*) src="refs/tags/$1" ;; esac
  git -C "${tmp}/repo" fetch --quiet --depth 1 --no-tags "$REPO" "+${src}:refs/sk/$1" 2>/dev/null
}

# "mode name" for each file directly in a ref's bin/, or in SOURCE's.
list_files() {
  if [ "$1" = "source" ]; then
    local f
    for f in "${SOURCE}"/bin/*; do
      [ -f "$f" ] || continue
      if [ -x "$f" ]; then echo "100755 $(basename "$f")"; else echo "100644 $(basename "$f")"; fi
    done
  else
    git -C "${tmp}/repo" ls-tree "refs/sk/$1" bin/ | awk '{ sub("^bin/", "", $4); print $1, $2, $4 }' \
      | while read -r mode type name; do
          [ "$type" = "blob" ] || continue
          echo "$mode $name"
        done
  fi
}

# Write a file of a ref (or SOURCE) to $3, with its mode.
materialize() {
  local ref="$1" mode="$2" name="$3" out="$4"
  case "$mode" in
    100755 | 100644) ;;
    *) die "bin/${name} in ${ref} is not a regular file (mode ${mode})." ;;
  esac
  printf '%s' "$name" | grep -qE '^[A-Za-z0-9._-]+$' || die "bin/${name} in ${ref} has a name this script won't copy."
  if [ "$ref" = "source" ]; then
    cp "${SOURCE}/bin/${name}" "$out"
  else
    git -C "${tmp}/repo" cat-file blob "refs/sk/${ref}:bin/${name}" > "$out"
  fi
  if [ "$mode" = "100755" ]; then chmod 755 "$out"; else chmod 644 "$out"; fi
}

# Make $tmp/<label>/ hold a ref's shared files; print their names.
build() {
  local ref="$1" label="$2" mode name
  mkdir -p "${tmp}/${label}"
  while read -r mode name; do
    [ -n "$name" ] || continue
    materialize "$ref" "$mode" "$name" "${tmp}/${label}/${name}"
    echo "$name"
  done < <(list_files "$ref")
}

if [ -n "$SOURCE" ]; then
  [ -d "${SOURCE}/bin" ] || die "SHELTERKIT_DEV_SOURCE has no bin/ directory."
  label="the local checkout at ${SOURCE}"
  FILES="$(build source new)"
else
  fetch_ref "$want" || die "could not fetch ${want} from ${REPO}."
  label="shelterkit-dev ${want}"
  FILES="$(build "$want" new)"
fi

case "
$FILES
" in
  *"
${SELF}
"*) ;;
  *) die "${label} shares no scripts: it has no bin/${SELF}. v1.1.0 is the first release that does." ;;
esac

is_shared() {
  case "
$FILES
" in *"
$1
"*) return 0 ;; esac
  return 1
}

# Copies in this plugin's bin/ that the release doesn't share, one per line.
stale() {
  local f
  for f in "${ROOT}"/bin/*; do
    [ -f "$f" ] || continue
    is_shared "$(basename "$f")" && continue
    if grep -qF "$NOTICE" "$f"; then basename "$f"; fi
  done
}

# --- check -------------------------------------------------------------------

if [ "$check" -eq 1 ]; then
  fail=0
  while IFS= read -r name; do
    dest="${ROOT}/bin/${name}"
    if [ ! -f "$dest" ]; then
      echo "MISSING  bin/${name}" >&2
      fail=1
    elif ! cmp -s "${tmp}/new/${name}" "$dest"; then
      echo "DIFFERS  bin/${name} differs from ${label}:" >&2
      diff -u "${tmp}/new/${name}" "$dest" | head -40 >&2 || true
      fail=1
    elif [ "$(x_of "${tmp}/new/${name}")" != "$(x_of "$dest")" ]; then
      if [ "$(x_of "${tmp}/new/${name}")" = x ]; then
        echo "MODE     bin/${name} must be executable, as in ${label}." >&2
      else
        echo "MODE     bin/${name} must not be executable, as in ${label}." >&2
      fi
      fail=1
    fi
  done <<< "$FILES"
  while IFS= read -r name; do
    [ -n "$name" ] || continue
    echo "EXTRA    bin/${name} is a copy from shelterkit-dev, which ${label} doesn't share." >&2
    fail=1
  done < <(stale)
  if [ -z "$SOURCE" ] && [ "$pin_count" -ne 1 ]; then
    echo "PINS     the workflows pin different shelterkit-dev refs: $(join "$pinned")." >&2
    fail=1
  fi
  if [ "$fail" -ne 0 ]; then
    echo "" >&2
    echo "The shared scripts must be exactly what the pinned release holds. To change one," >&2
    echo "change jwincek/shelterkit-dev and tag a release, then run bin/sync-shelterkit-dev.sh vX.Y.Z." >&2
    echo "If Dependabot moved the pins, run bin/sync-shelterkit-dev.sh on its branch." >&2
    exit 1
  fi
  echo "The shared scripts match ${label}: $(join "$FILES")."

  # A newer release is worth knowing about, but is not an error: Dependabot
  # proposes it, and plugins take it up when they are ready to.
  if [ -z "$SOURCE" ] && printf '%s' "$want" | grep -qE '^v'; then
    newest="$(git ls-remote --tags --refs "$REPO" 'v*' 2>/dev/null \
      | sed -n 's#.*refs/tags/\(v[0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*\)$#\1#p' \
      | sort -t. -k1.2,1n -k2,2n -k3,3n | tail -1)"
    if [ -n "$newest" ] && [ "$newest" != "$want" ]; then
      highest="$(printf '%s\n%s\n' "$newest" "$want" | sort -t. -k1.2,1n -k2,2n -k3,3n | tail -1)"
      if [ "$highest" = "$newest" ]; then
        msg="shelterkit-dev ${newest} is available; this plugin pins ${want}."
        if [ -n "${GITHUB_ACTIONS:-}" ]; then echo "::notice::${msg}"; else echo "$msg"; fi
      fi
    fi
  fi
  exit 0
fi

# --- sync --------------------------------------------------------------------

mkdir -p "${ROOT}/bin"

# Copies of scripts the release no longer shares.
while IFS= read -r name; do
  [ -n "$name" ] || continue
  rm -f "${ROOT}/bin/${name}"
  echo "Deleted bin/${name}: a copy from shelterkit-dev, which ${label} doesn't share."
done < <(stale)

changed=""
while IFS= read -r name; do
  [ "$name" != "$SELF" ] || continue
  dest="${ROOT}/bin/${name}"
  if [ ! -f "$dest" ] || ! cmp -s "${tmp}/new/${name}" "$dest"; then
    cp "${tmp}/new/${name}" "${dest}.new"
    mv -f "${dest}.new" "$dest"
    changed="${changed} ${name}"
  elif [ "$(x_of "${tmp}/new/${name}")" != "$(x_of "$dest")" ]; then
    changed="${changed} ${name}"
  fi
  if [ "$(x_of "${tmp}/new/${name}")" = x ]; then chmod 755 "$dest"; else chmod 644 "$dest"; fi
done <<< "$FILES"

# Move every pin to the release named.
if [ -z "$SOURCE" ] && [ -n "$named" ]; then
  for f in "${workflows[@]}"; do
    grep -qE "$PIN_RE" "$f" || continue
    WANT="$want" perl -pi -e 's{(jwincek/shelterkit-dev/\.github/workflows/[A-Za-z0-9._-]+)\@(?:v\d+\.\d+\.\d+|[0-9a-f]{40})}{$1\@$ENV{WANT}}g' "$f"
  done
  [ "$(pins)" = "$want" ] || die "could not move every shelterkit-dev pin to ${want}: they are now $(join "$(pins)")."
fi

if [ -n "$changed" ]; then
  echo "Copied from ${label}:${changed}."
fi
echo "The shared scripts now match ${label}: $(join "$FILES")."
if [ -z "$SOURCE" ] && [ -n "$named" ] && [ "$pinned" != "$want" ]; then
  echo "Every shelterkit-dev pin in .github/workflows is now ${want}."
fi

# Last, because it replaces the file running now. A rename gives the new
# script a new file, and bash goes on reading the old one to the end.
if ! cmp -s "${tmp}/new/${SELF}" "${ROOT}/bin/${SELF}"; then
  cp "${tmp}/new/${SELF}" "${ROOT}/bin/${SELF}.new"
  chmod 755 "${ROOT}/bin/${SELF}.new"
  mv -f "${ROOT}/bin/${SELF}.new" "${ROOT}/bin/${SELF}"
  echo "bin/${SELF} now matches ${label}."
fi
