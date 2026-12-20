#!/usr/bin/env bash
#
# Verify the WordPress.org screenshots line up with their captions.
#
# `screenshot-N.png` binds to the Nth line of the readme's `== Screenshots ==`
# section. The pairing is positional — there is no filename matching — so a
# gap in the numbering or a caption without an image fails silently on the
# listing page: captions attach to the wrong image, or disappear.
#
# A screenshot may be .png, .jpg, .jpeg or .gif, in lower case. Translated
# screenshots (screenshot-1-de.png) are left alone.
#
# Usage:
#   bin/check-screenshots.sh
#
# Shared by the ShelterKit plugins. The canonical copy lives in
# https://github.com/jwincek/shelterkit-dev; plugins carry the copy from the
# release their workflows pin, unchanged. Change it there.
#
set -uo pipefail

cd "$( dirname "${BASH_SOURCE[0]}" )/.." || exit 1

README="readme.txt"
ASSETS=".wordpress-org"

fail=0
err() { printf '  FAIL  %s\n' "$1"; fail=1; }
ok()  { printf '  ok    %s\n' "$1"; }

[ -f "$README" ] || { echo "No ${README} here."; exit 1; }

# Caption lines: "1. Some text" between == Screenshots == and the next section.
captions=$(awk '/^== Screenshots ==/{f=1;next} /^== /{f=0} f && /^[0-9]+\./' "$README")
caption_count=$(printf '%s' "$captions" | grep -c . || true)

# Captions must be numbered 1..N with no gaps, in order.
expected=1
while IFS= read -r line; do
  [ -n "$line" ] || continue
  num=${line%%.*}
  if [ "$num" != "$expected" ]; then
    err "caption numbering: expected ${expected}. but found '${line:0:40}...'"
  fi
  expected=$(( expected + 1 ))
done <<< "$captions"

# Screenshot files, as their numbers. WordPress.org reads only lower-case
# names, so an upper-case one is reported rather than counted.
shots=""
if [ -d "$ASSETS" ]; then
  for f in "$ASSETS"/*; do
    [ -f "$f" ] || continue
    name=$(basename "$f")
    lower=$(printf '%s' "$name" | tr '[:upper:]' '[:lower:]')
    printf '%s' "$lower" | grep -qE '^screenshot-[0-9]+\.(png|jpg|jpeg|gif)$' || continue
    if [ "$name" != "$lower" ]; then
      err "${name}: WordPress.org reads only lower-case names; rename it ${lower}"
      continue
    fi
    num=${name#screenshot-}
    num=${num%%.*}
    shots="${shots}${num} ${name}"$'\n'
  done
fi

shot_count=$(printf '%s' "$shots" | grep -c . || true)

echo "readme captions: ${caption_count}"
echo "screenshot files: ${shot_count}"
echo

if [ "$shot_count" -eq 0 ]; then
  err "no screenshot-N.png or .jpg in ${ASSETS}/ — the listing page will show none"
  echo
  if [ -f bin/capture-screenshots.js ]; then
    echo "Generate drafts with bin/capture-screenshots.js, then copy the keepers"
    echo "into ${ASSETS}/ numbered to match the readme captions."
  else
    echo "Add the screenshots to ${ASSETS}/, numbered to match the readme captions."
  fi
  exit 1
fi

# Two files for one number: WordPress.org shows one of them, not both.
dupes=$(printf '%s' "$shots" | awk '{print $1}' | sort -n | uniq -d)
for n in $dupes; do
  err "more than one file for screenshot ${n}: $(printf '%s' "$shots" | awk -v n="$n" '$1 == n {print $2}' | tr '\n' ' ')"
done

if [ "$caption_count" = "$shot_count" ]; then
  ok "caption count matches screenshot count (${caption_count})"
else
  err "readme has ${caption_count} captions but ${ASSETS}/ has ${shot_count} screenshots"
fi

# Every 1..N must exist as a file, with no gaps.
i=1
while [ "$i" -le "$caption_count" ]; do
  file=$(printf '%s' "$shots" | awk -v n="$i" '$1 == n {print $2; exit}')
  if [ -n "$file" ]; then
    ok "${file} present"
  else
    err "screenshot-${i} missing — caption ${i} will attach to the wrong image"
  fi
  i=$(( i + 1 ))
done

echo
if [ "$fail" -ne 0 ]; then
  echo "Screenshots and captions are out of step."
  exit 1
fi
echo "Screenshots and captions agree."
