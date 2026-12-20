#!/usr/bin/env bash
#
# Tests for bin/sync-shelterkit-dev.sh. They run it in a sample plugin against
# a throwaway shelterkit-dev with these releases, so they need no network:
#
#   v0.1.0   no bin/ at all
#   v0.9.0   an older release: shares old-tool.sh, has no check-screenshots.sh,
#            and its sync script differs from this checkout's
#   v0.10.0  this checkout's bin/, exactly
#   v0.11.0  the same files, released later (for the "newer release" notice)
#
# Usage: tests/test-sync.sh

set -euo pipefail

HERE="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.invalid
export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.invalid
unset SHELTERKIT_DEV_SOURCE GITHUB_ACTIONS

passed=0
failed=0
ok() { passed=$((passed + 1)); echo "ok    $1"; }
no() { failed=$((failed + 1)); echo "FAIL  $1"; }
show() { printf '%s\n' "$1" | sed 's/^/        /'; }

# expect_ok NAME CMD...: CMD succeeds.
expect_ok() {
  local name="$1" out
  shift
  if out="$("$@" 2>&1)"; then ok "$name"; else no "$name"; show "$out"; fi
}

# expect_fail NAME PATTERN CMD...: CMD fails and says PATTERN.
expect_fail() {
  local name="$1" pattern="$2" out
  shift 2
  if out="$("$@" 2>&1)"; then
    no "$name (it succeeded)"; show "$out"
  elif printf '%s' "$out" | grep -qE -- "$pattern"; then
    ok "$name"
  else
    no "$name (no '${pattern}' in its output)"; show "$out"
  fi
}

# expect NAME CMD...: a condition holds.
expect() {
  local name="$1"
  shift
  if "$@"; then ok "$name"; else no "$name"; fi
}

# --- the throwaway shelterkit-dev -----------------------------------------------

remote="${work}/shelterkit-dev"
git init --quiet -b main "$remote"
git -C "$remote" config uploadpack.allowAnySHA1InWant true
release() {
  git -C "$remote" add -A
  git -C "$remote" commit --quiet --allow-empty -m "$1"
  git -C "$remote" tag -a "$1" -m "$1"
}

echo "# shelterkit-dev" > "${remote}/README.md"
release v0.1.0

mkdir -p "${remote}/bin"
cp -p "${HERE}/bin/sync-shelterkit-dev.sh" "${HERE}/bin/install-wp-tests.sh" "${remote}/bin/"
echo "# as released in v0.9.0" >> "${remote}/bin/sync-shelterkit-dev.sh"
# A shared script v0.10.0 retires: it carries the shared notice, as every shared script must.
sed -n '1,6p' "${HERE}/bin/sync-shelterkit-dev.sh" > "${remote}/bin/old-tool.sh"
echo 'echo old' >> "${remote}/bin/old-tool.sh"
chmod 755 "${remote}/bin/old-tool.sh"
release v0.9.0

rm -rf "${remote:?}/bin"
cp -Rp "${HERE}/bin" "${remote}/bin"
release v0.10.0
sha="$(git -C "$remote" rev-parse HEAD)"

echo "later" >> "${remote}/README.md"
release v0.11.0

export SHELTERKIT_DEV_REPO="file://${remote}"

# --- the sample plugin -----------------------------------------------------------

plugin="${work}/plugin"
mkdir -p "${plugin}/bin" "${plugin}/.github/workflows"
wf="${plugin}/.github/workflows/release.yml"
cat > "$wf" <<'YAML'
jobs:
  dry-run:
    # A pin in a comment, jwincek/shelterkit-dev/.github/workflows/release-plugin.yml@v0.0.9, isn't read.
    uses: jwincek/shelterkit-dev/.github/workflows/release-plugin.yml@v0.9.0
  publish:
    uses: jwincek/shelterkit-dev/.github/workflows/release-plugin.yml@v0.9.0
YAML
printf '#!/usr/bin/env bash\necho mine\n' > "${plugin}/bin/own-tool.sh"
chmod 755 "${plugin}/bin/own-tool.sh"
own_before="$(cat "${plugin}/bin/own-tool.sh")"
printf 'a hand-made copy from before the sync\n' > "${plugin}/bin/install-wp-tests.sh"
cp -p "${HERE}/bin/sync-shelterkit-dev.sh" "${plugin}/bin/"

sync="${plugin}/bin/sync-shelterkit-dev.sh"
blob() { git -C "$remote" cat-file blob "$1:bin/$2"; }
pins_are() {
  local want="$1" got
  got="$(grep -vE '^[[:space:]]*#' "$wf" | grep -oE 'release-plugin\.yml@[^[:space:]]+' | sed 's/.*@//' | sort -u)"
  [ "$got" = "$want" ]
}
same_as() { [ "$(cat "${plugin}/bin/$2")" = "$(blob "$1" "$2")" ]; }

# --- every shared script says where it lives -------------------------------------

for f in "${HERE}"/bin/*; do
  expect "$(basename "$f") says it is shared from shelterkit-dev" \
    grep -q "The canonical copy lives in" "$f"
done

# --- the first copy ----------------------------------------------------------------

expect_ok "sync v0.9.0 copies that release" "$sync" v0.9.0
expect "it replaced the plugin's earlier install-wp-tests.sh" same_as v0.9.0 install-wp-tests.sh
expect "it copied old-tool.sh" same_as v0.9.0 old-tool.sh
expect "it copied v0.9.0's sync script" same_as v0.9.0 sync-shelterkit-dev.sh
expect "it left the plugin's own script alone" [ "$(cat "${plugin}/bin/own-tool.sh")" = "$own_before" ]
expect "the pins still say v0.9.0" pins_are v0.9.0
expect_ok "--check passes" "$sync" --check

# --- Dependabot moves the pins -----------------------------------------------------

sed -i.bak 's/release-plugin\.yml@v0\.9\.0/release-plugin.yml@v0.10.0/' "$wf" && rm -f "${wf}.bak"
expect_fail "--check fails once the pins move and the copies don't" "MISSING|DIFFERS" "$sync" --check
expect_ok "a sync with no argument follows the pins" "$sync"
expect "it deleted old-tool.sh, which v0.10.0 doesn't share" [ ! -e "${plugin}/bin/old-tool.sh" ]
expect "it added check-screenshots.sh" same_as v0.10.0 check-screenshots.sh
expect "check-screenshots.sh is executable" [ -x "${plugin}/bin/check-screenshots.sh" ]
expect "it replaced the sync script with v0.10.0's" same_as v0.10.0 sync-shelterkit-dev.sh
expect_ok "--check passes" "$sync" --check

# --- going back, and copies that are no longer shared --------------------------------

expect_ok "sync v0.9.0 goes back" "$sync" v0.9.0
expect "it moved both pins to v0.9.0" pins_are v0.9.0
expect "it deleted check-screenshots.sh, which v0.9.0 doesn't share" [ ! -e "${plugin}/bin/check-screenshots.sh" ]
expect "it restored old-tool.sh" same_as v0.9.0 old-tool.sh
expect "it left the plugin's own script alone" [ "$(cat "${plugin}/bin/own-tool.sh")" = "$own_before" ]
expect_ok "sync v0.10.0" "$sync" v0.10.0
expect "it deleted old-tool.sh again" [ ! -e "${plugin}/bin/old-tool.sh" ]

blob v0.9.0 old-tool.sh > "${plugin}/bin/old-tool.sh"
expect_fail "--check reports a copy the release doesn't share" "EXTRA    bin/old-tool.sh" "$sync" --check
grep -vF "jwincek/shelterkit-dev" "${plugin}/bin/old-tool.sh" > "${work}/kept" || true
mv "${work}/kept" "${plugin}/bin/old-tool.sh"
expect_ok "without the notice, it is the plugin's own: --check passes" "$sync" --check
expect_ok "and a sync keeps it" "$sync"
expect "it is still there" [ -f "${plugin}/bin/old-tool.sh" ]
rm -f "${plugin}/bin/old-tool.sh"
expect "the pins say v0.10.0" pins_are v0.10.0
expect_ok "--check passes" "$sync" --check

# --- what --check catches ------------------------------------------------------------

echo "# edited here" >> "${plugin}/bin/install-wp-tests.sh"
expect_fail "--check catches an edited copy" "DIFFERS  bin/install-wp-tests.sh" "$sync" --check
expect_ok "a sync repairs it" "$sync"
expect_ok "--check passes" "$sync" --check

chmod 644 "${plugin}/bin/check-screenshots.sh"
expect_fail "--check catches a lost executable bit" "MODE     bin/check-screenshots.sh must be executable" "$sync" --check
expect_ok "a sync repairs it" "$sync"
expect "check-screenshots.sh is executable again" [ -x "${plugin}/bin/check-screenshots.sh" ]

rm -f "${plugin}/bin/install-wp-tests.sh"
expect_fail "--check catches a missing copy" "MISSING  bin/install-wp-tests.sh" "$sync" --check
expect_ok "a sync repairs it" "$sync"

# Move only the first pin.
awk 'done == 0 && /release-plugin\.yml@v0\.10\.0/ && !/^[[:space:]]*#/ { sub(/@v0\.10\.0/, "@v0.9.0"); done = 1 } { print }' "$wf" > "${wf}.new"
mv "${wf}.new" "$wf"
expect_fail "--check fails when the pins disagree" "different shelterkit-dev refs" "$sync" --check
expect_fail "a sync with no argument won't guess between them" "different shelterkit-dev refs" "$sync"
expect_ok "a sync naming a release settles them" "$sync" v0.10.0
expect "both pins say v0.10.0" pins_are v0.10.0

# --- other refs ----------------------------------------------------------------------

expect_ok "sync to a full commit SHA" "$sync" "$sha"
expect "both pins name the commit" pins_are "$sha"
expect_ok "--check passes on a commit pin" "$sync" --check
expect_ok "sync back to v0.10.0" "$sync" v0.10.0

out="$("$sync" --check 2>&1)"
expect "--check mentions a newer release" grep -q "v0.11.0 is available" <<< "$out"

expect_fail "a release with no bin/ is refused" "shares no scripts" "$sync" v0.1.0
expect "and nothing moved" pins_are v0.10.0
expect_fail "a release that doesn't exist is refused" "could not fetch v9.9.9" "$sync" v9.9.9
expect_fail "a short or odd argument is refused" "unknown argument" "$sync" 1.2
expect_fail "two arguments are refused" "too many arguments" "$sync" v0.10.0 --check

cp "$wf" "${work}/release.yml.keep"
sed -i.bak 's/release-plugin\.yml@v0\.10\.0/release-plugin.yml@main/' "$wf" && rm -f "${wf}.bak"
expect_fail "a branch pin is refused" "never a branch" "$sync" --check
mv "${work}/release.yml.keep" "$wf"

mv "$wf" "${work}/release.yml.keep"
expect_fail "no pin at all is refused" "no workflow in .github/workflows uses a shelterkit-dev workflow" "$sync" --check
mv "${work}/release.yml.keep" "$wf"

# --- developing shelterkit-dev ----------------------------------------------------------

expect_ok "--check against a local checkout" env SHELTERKIT_DEV_SOURCE="$HERE" "$sync" --check
expect_fail "a local checkout and a release together are refused" "no release to name" env SHELTERKIT_DEV_SOURCE="$HERE" "$sync" v0.10.0
expect "the pins are untouched" pins_are v0.10.0

echo
echo "${passed} passed, ${failed} failed."
[ "$failed" -eq 0 ]
