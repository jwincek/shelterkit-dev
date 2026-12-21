# Changelog

Callers pin a tag, so each entry says what changes for a plugin that moves its pin to that version.

## [1.4.0] - 2026-12-20

- **`ci-plugin.yml`, the checks every plugin runs** on each push and pull request (jwincek/shelterkit-profile#16). A plugin's `ci.yml` calls it, keeps its own checks in jobs beside it, and ends with a "CI passed" job that needs them all. It runs the shared-copy checks, `bin/versions.php check`, `composer lint`, `php -l`, PHPUnit, the JavaScript and CSS lint, the translation template check, the build and Plugin Check. The README's "Checking a plugin" shows a caller.
  - **The PHP versions follow the plugin's `Requires PHP`:** PHPUnit runs on it with every WordPress version in `wp-versions`, and on `php-newest` (default 8.6) with the newest. `php -l` runs on every PHP version from `Requires PHP` to `php-newest`.
  - **Plugin Check runs on the newest WordPress in `wp-versions`,** in place of each plugin's own `wp-version`.
  - **Every check is renamed** "Shared CI / ...", so a plugin moving to it should make branch protection require only "CI passed".
- **`bin/versions.php` reads `ci-plugin.yml`'s `wp-versions:` input** as the WordPress versions CI tests, and holds its lowest and highest to `Requires at least` and `Tested up to`, as it already did for `wp:` in a matrix.
- **`release-plugin.yml` runs `php -l` on every built PHP file** with `php-version`, the plugins' floor, before anything is published. Donations' own build script did this until 1.3.0 replaced it; since then nothing did.

## [1.3.0] - 2026-12-20

- **`bin/build-dist.sh`, one build script** in place of each plugin's own (jwincek/shelterkit-profile#16). It builds `build/<slug>/`, or with `--zip` the zip too, from `.distignore`, and prints the version last. The build must then pass every check any plugin's script had:
  - every file is tracked by git;
  - every top-level entry is on the plugin's `build-allow` list;
  - every PHP file refuses direct requests;
  - every path on `build-require`, the main file and `readme.txt` are there;
  - every `block.json` is there.

  It reports every problem in one run. `.DS_Store` files are always left out.
- **Settings:** `build-allow` (required) and `build-require` (optional) go in `composer.json` under `extra.shelterkit-dev`, beside the version script's, and `bin/versions.php` now accepts them. Each script rejects a setting neither knows.

  Moving a pin to this version changes nothing by itself. A plugin takes up the script by syncing, which replaces its own `bin/build-dist.sh`, and adding `build-allow`. Two checks some plugins had are gone:
  - the list of known development files, which the allowlist covers;
  - Donations' check of the shared profile's text domain, which `bin/sync-shelter-profile.sh --check` already fails on.

  Donations' optional output-folder argument is gone too: the build is always `build/<slug>/`.
- CI runs the build script's tests on PHP 8.1 and the latest PHP.

## [1.2.0] - 2026-12-20

- **`bin/versions.php`, one version script** in place of Donations' and Events' `check-versions.sh` and Pets' `bump-version.php` (jwincek/shelterkit-profile#16):
  - `check [vX.Y.Z]` checks every place a plugin records its version against the plugin header, and that its stated requirements agree with each other, with `composer.json` and with the WordPress versions CI tests. Given a tag, it checks the tag too.
  - `set X.Y.Z` writes the version everywhere it can, dates `CHANGELOG.md`'s `## [Unreleased]` heading and its link references, lists what's left by hand, then checks.
  - Settings go in `composer.json` under `extra.shelterkit-dev`: `block-versions` (`plugin` or `own`; required if the plugin has a `block.json`) and `version-constant` (optional).

  Moving a pin to this version changes nothing by itself. A plugin takes up the script by syncing, adding the settings, and calling `bin/versions.php check` where it called its own script. It doesn't repeat Donations' check that the shared profile registers its own version: `bin/sync-shelter-profile.sh --check` already fails on that.
- CI tests the version script on PHP 8.1 and on the latest PHP.

## [1.1.0] - 2026-12-20

- **Shared scripts in `bin/`,** which a plugin copies into its own `bin/` with the new `bin/sync-shelterkit-dev.sh`, from the release its workflows pin. `bin/sync-shelterkit-dev.sh --check` in CI keeps the copies exact.

  Moving a pin to this version changes nothing by itself: `release-plugin.yml` is unchanged. A plugin takes up the scripts by running the sync and adding the `--check` job (see the README).

  The scripts:
  - `install-wp-tests.sh`: the plugins' script, unchanged apart from the shared notice. With no version given, it installs WordPress 7.2; Pets' copy said 7.1.
  - `check-screenshots.sh`: Donations' and Events' script, improved:
    - `.jpg`, `.jpeg` and `.gif` screenshots now count;
    - translated screenshots (`screenshot-1-de.png`) are left alone;
    - two files for one number, or an upper-case name, now fail.
- CI runs shellcheck and tests on the shared scripts.

## [1.0.0] - 2026-12-20

- **`release-plugin.yml`, a reusable release workflow** for the ShelterKit plugins. From a version tag it:
  - refuses a tag that isn't on `main`, or that disagrees with the plugin header or `readme.txt`'s `Stable tag`;
  - runs the plugin's own checks, if it passes any;
  - builds `build/<slug>/` with the plugin's build script, checks the built version and makes the zip;
  - creates or refreshes the GitHub release with the zip and the notes;
  - deploys the same folder to WordPress.org last, skipping the deploy until the SVN credentials exist.

  With `dry-run: true` it builds and checks without publishing, for pull requests. It brings together the release steps of ShelterKit Pets 3.3.0, Donations 4.3.0 and Events 2.3.1 (jwincek/shelterkit-profile#16).
- CI runs actionlint, with shellcheck, on every workflow.
