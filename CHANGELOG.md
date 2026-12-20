# Changelog

Callers pin a tag, so each entry says what changes for a plugin that moves its pin to that version.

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
