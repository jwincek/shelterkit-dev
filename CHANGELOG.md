# Changelog

Callers pin a tag, so each entry says what changes for a plugin that moves its pin to that version.

## [1.0.0] - 2026-12-20

- **`release-plugin.yml`, a reusable release workflow** for the ShelterKit plugins. From a version tag it:
  - refuses a tag that isn't on `main`, or that disagrees with the plugin header or `readme.txt`'s `Stable tag`;
  - runs the plugin's own checks, if it passes any;
  - builds `build/<slug>/` with the plugin's build script, checks the built version and makes the zip;
  - creates or refreshes the GitHub release with the zip and the notes;
  - deploys the same folder to WordPress.org last, skipping the deploy until the SVN credentials exist.

  With `dry-run: true` it builds and checks without publishing, for pull requests. It brings together the release steps of ShelterKit Pets 3.3.0, Donations 4.3.0 and Events 2.3.1 (jwincek/shelterkit-profile#16).
- CI runs actionlint, with shellcheck, on every workflow.
