# ShelterKit Dev

Shared development tooling for the ShelterKit WordPress plugins ([Pets](https://github.com/jwincek/shelterkit-pets), [Donations](https://github.com/jwincek/shelterkit-donations), [Events](https://github.com/jwincek/shelterkit-events)), [ShelterKit Profile](https://github.com/jwincek/shelterkit-profile) and the [ShelterKit theme](https://github.com/jwincek/shelterkit-theme): their CI and release workflows and the scripts those run.

Nothing here ships to a site.

## What's here

| File | What it is |
|---|---|
| [`.github/workflows/release-plugin.yml`](.github/workflows/release-plugin.yml) | The release steps every plugin shares: tag checks, build, zip, GitHub release, WordPress.org deploy. |
| [`bin/sync-shelterkit-dev.sh`](bin/sync-shelterkit-dev.sh) | Copies the shared scripts into a plugin, and checks the copies. See [Shared scripts](#shared-scripts). |
| [`bin/install-wp-tests.sh`](bin/install-wp-tests.sh) | Installs WordPress, its PHPUnit test library and a test database. |
| [`bin/check-screenshots.sh`](bin/check-screenshots.sh) | Checks that the WordPress.org screenshots and the readme's captions line up. |
| [`bin/versions.php`](bin/versions.php) | Checks, or sets, every place a plugin records its version, and checks that its stated requirements agree with each other and with CI. See [Version numbers](#version-numbers). |

Still to come, as planned in [jwincek/shelterkit-profile#16](https://github.com/jwincek/shelterkit-profile/issues/16#issuecomment-7896096275): one `build-dist.sh`, and a shared CI workflow.

## Releasing a plugin

A plugin's `release.yml` keeps what is specific to it (its test suites, its own checks) in a job of its own, and calls this workflow to publish:

```yaml
on:
  push:
    tags: ['v*']
  workflow_dispatch:
    inputs:
      tag:
        description: Existing tag to release again (e.g. v1.2.0)
        required: true
        type: string
  pull_request:
    paths:
      - .github/workflows/release.yml
      - bin/build-dist.sh
      - .distignore
      - readme.txt
      - shelterkit-example.php

permissions:
  contents: read

jobs:
  # The release steps on a pull request that changes how the plugin is
  # released, or its version: built and checked, nothing published.
  dry-run:
    if: github.event_name == 'pull_request'
    uses: jwincek/shelterkit-dev/.github/workflows/release-plugin.yml@v1.0.0
    with:
      slug: shelterkit-example
      dry-run: true

  publish:
    if: github.event_name != 'pull_request'
    permissions:
      contents: write
    uses: jwincek/shelterkit-dev/.github/workflows/release-plugin.yml@v1.0.0
    with:
      slug: shelterkit-example
      tag: ${{ inputs.tag }}
    secrets:
      SVN_USERNAME: ${{ secrets.SVN_USERNAME }}
      SVN_PASSWORD: ${{ secrets.SVN_PASSWORD }}
```

To run the plugin's own tests first, add a job that checks out `${{ inputs.tag }}` and give `publish` a `needs:` on it.

### What it does, in order

1. **The tag must be on `main`.** A tag cut from a release branch points at a commit `main` never takes once the branch is squash-merged.
2. **The tag, the plugin header's `Version:` and `readme.txt`'s `Stable tag:` must agree.** WordPress.org serves whatever `Stable tag` names, so a mismatch ships the wrong version, or nothing.
3. **`pre-build-command`,** if given: the plugin's own checks.
4. **`build-command`** (default `bin/build-dist.sh`) builds `build/<slug>/`. The workflow checks the built version, makes `build/<slug>-<version>.zip` and keeps it with the run for 14 days.
5. **`notes-command`,** if given, prints the release notes. Otherwise the notes say "See CHANGELOG.md for details."
6. **The GitHub release is created,** or on a re-run its zip and notes are replaced.
7. **The deploy to WordPress.org comes last,** from `build/<slug>/`, so WordPress.org serves exactly the files in the zip. It's skipped, with a notice, until `SVN_USERNAME` and `SVN_PASSWORD` exist. The GitHub release comes first so that a failed deploy, for example before the plugin is approved, still leaves an installable zip.

With `dry-run: true`, it skips 6 and 7, and a pull request without a tag checks the version in the plugin header.

### Inputs

| Input | Default | |
|---|---|---|
| `slug` | (required) | Main file `<slug>.php`, build folder `build/<slug>/`, WordPress.org slug |
| `tag` | the pushed tag | For a manual re-run of an existing tag |
| `dry-run` | `false` | Build and check only |
| `php-version` | `8.1` | The plugins' `Requires PHP` floor |
| `pre-build-command` | none | The plugin's own checks. `TAG` and `VERSION` are set |
| `build-command` | `bin/build-dist.sh` | Must leave `build/<slug>/` |
| `notes-command` | none | Prints Markdown. `TAG` and `VERSION` are set |
| `assets-dir` | `.wordpress-org` | Synced to WordPress.org's `assets/` |
| `default-branch` | `main` | The branch every tag must be on |

## Shared scripts

Everything in [`bin/`](bin/) is shared, and only what is shared goes there. A plugin carries a copy of each script in its own `bin/`, byte for byte, so the scripts run on a laptop and in any CI job with nothing to install. The plugin's own scripts sit beside them and are never touched.

The copies come from the release the plugin's workflows already pin, so a plugin's workflows and scripts always come from the same release:

```sh
bin/sync-shelterkit-dev.sh v1.1.0   # copy release v1.1.0 and move every pin to it
bin/sync-shelterkit-dev.sh          # copy the release the pins name
bin/sync-shelterkit-dev.sh --check  # in CI: fail unless the copies are exactly that release's
```

- **When Dependabot moves the pins,** `--check` fails on its pull request until someone runs `bin/sync-shelterkit-dev.sh` on that branch and pushes the result.
- **Each shared script starts with a notice** saying it is shared from here. The notice marks a file as a copy. A sync deletes a copy the release no longer shares, and `--check` reports one. To keep such a script as the plugin's own, take the notice out.
- **A full commit SHA works in place of a release,** to try a pull request here from a plugin's pull request before tagging.
- **`SHELTERKIT_DEV_SOURCE=/path/to/shelterkit-dev`** uses a local checkout as it stands, and neither reads nor moves the pins.

A plugin's first copy:

```sh
curl -fsSL -o bin/sync-shelterkit-dev.sh \
  https://raw.githubusercontent.com/jwincek/shelterkit-dev/v1.1.0/bin/sync-shelterkit-dev.sh
chmod +x bin/sync-shelterkit-dev.sh
bin/sync-shelterkit-dev.sh v1.1.0
```

Then add a CI job that runs `bin/sync-shelterkit-dev.sh --check`.

### Version numbers

`bin/versions.php` takes the plugin header's `Version:` as the truth and checks every other place that records it:

- the version constant (the main file's one string constant ending in `_VERSION`);
- `readme.txt`'s `Stable tag`, and a `= X.Y.Z =` section in its changelog;
- `package.json`, and `package-lock.json` in both places it repeats it;
- every `block.json`, if the plugin keeps its blocks' versions in step;
- the release tag of each `git:directory` resource in `.wordpress-org/blueprints/`;
- the `.pot` file's `Project-Id-Version`;
- `CHANGELOG.md`'s newest heading, and its link reference if the file keeps them;
- no `*.asset.php` hard-codes a version, which would never change on release.

It also checks that `Requires at least` and `Requires PHP` agree between the plugin header and `readme.txt`, that `composer.json`'s PHP constraint and platform match `Requires PHP`, and that the WordPress versions the workflows test run from `Requires at least` to `Tested up to`, with Plugin Check on `Tested up to`.

```sh
bin/versions.php check                 # in CI, on every pull request
bin/versions.php check "$TAG"          # in release.yml's pre-build-command: the tag matches too
bin/versions.php set 1.2.0 --dry-run   # what set would change
bin/versions.php set 1.2.0             # write it everywhere, date the changelog, then check
```

`set` also turns `CHANGELOG.md`'s `## [Unreleased]` into `## [1.2.0] - <today>` and updates its link references. It leaves two steps to a person, and lists them: the `readme.txt` changelog section, and regenerating the `.pot` if strings changed. It refuses a version lower than the current one.

Settings go in the plugin's `composer.json`:

```json
"extra": {
  "shelterkit-dev": {
    "block-versions": "plugin"
  }
}
```

- **`block-versions`:** `"plugin"` if every `block.json` carries the plugin's version, so each release refreshes the blocks' cached scripts; `"own"` if each block keeps its own. Required when the plugin has a `block.json`.
- **`version-constant`:** the constant's name, needed only if the main file defines more than one string constant ending in `_VERSION`.

It exits 0 when everything agrees, 1 when something doesn't, and 2 when the arguments or settings are wrong. It needs PHP 8.1 or later and nothing else.

## Rules

1. **Callers pin an exact tag** (`@v1.0.0`), never `@main` or a moving tag. A change here reaches a plugin only when the plugin moves its pin. Each plugin's Dependabot already watches its GitHub Actions and proposes the new tag.
2. **A change that breaks a caller** (a removed or renamed input, a changed default) **needs a new major version.** [CHANGELOG.md](CHANGELOG.md) says what changes for a plugin that moves its pin.
3. **Nothing specific to one plugin lives here.** These stay in the plugin:
   - Pets' config validation;
   - Donations' WooCommerce setup;
   - Events' download of The Events Calendar;
   - each plugin's screenshot capture and test suites.
4. **No secrets are stored here.** The WordPress.org credentials stay in each plugin's repository and are passed in by name, not with `secrets: inherit`.
5. **Changes go through a pull request**, where CI runs actionlint and shellcheck on every workflow, and shellcheck, PHP's syntax check and the tests in [`tests/`](tests/) on the shared scripts. Before tagging, try a change from a plugin pull request pinned to the branch's commit: its dry-run job runs the real thing.
6. **Releasing a version here:** a pull request dates its [CHANGELOG.md](CHANGELOG.md) entry. Once it's merged, tag the merge commit (`vX.Y.Z`) and publish a GitHub release whose notes are that entry, so Dependabot's pull requests in the plugins show what changed.

## Not here

`bin/sync-shelter-profile.sh` stays in ShelterKit Profile, because it's part of how the profile is copied into each plugin.

## License

GPL-2.0-or-later, like the plugins. See [LICENSE](LICENSE).
