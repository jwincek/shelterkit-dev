# ShelterKit Dev

Shared development tooling for the ShelterKit WordPress plugins ([Pets](https://github.com/jwincek/shelterkit-pets), [Donations](https://github.com/jwincek/shelterkit-donations), [Events](https://github.com/jwincek/shelterkit-events)), [ShelterKit Profile](https://github.com/jwincek/shelterkit-profile) and the [ShelterKit theme](https://github.com/jwincek/shelterkit-theme): their CI and release workflows and the scripts those run.

Nothing here ships to a site.

## What's here

| File | What it is |
|---|---|
| [`AGENTS.md`](AGENTS.md) | How coding agents should work on this repository. `CLAUDE.md` loads it for Claude Code. |
| [`.github/workflows/ci-plugin.yml`](.github/workflows/ci-plugin.yml) | The checks every plugin runs on each push and pull request: coding standards, PHP syntax, PHPUnit, versions, copies, translations, the build and Plugin Check. See [Checking a plugin](#checking-a-plugin). |
| [`.github/workflows/release-plugin.yml`](.github/workflows/release-plugin.yml) | The release steps every plugin shares: tag checks, build, zip, GitHub release, WordPress.org deploy. |
| [`bin/sync-shelterkit-dev.sh`](bin/sync-shelterkit-dev.sh) | Copies the shared scripts into a plugin, and checks the copies. See [Shared scripts](#shared-scripts). |
| [`bin/install-wp-tests.sh`](bin/install-wp-tests.sh) | Installs WordPress, its PHPUnit test library and a test database. |
| [`bin/check-screenshots.sh`](bin/check-screenshots.sh) | Checks that the WordPress.org screenshots and the readme's captions line up. |
| [`bin/build-dist.sh`](bin/build-dist.sh) | Builds what the plugin ships, `build/<slug>/` and optionally its zip, and fails if anything that shouldn't ship got in or anything needed is missing. See [Building the package](#building-the-package). |
| [`bin/versions.php`](bin/versions.php) | Checks, or sets, every place a plugin records its version, and checks that its stated requirements agree with each other and with CI. See [Version numbers](#version-numbers). |

## Checking a plugin

A plugin's `ci.yml` calls `ci-plugin.yml` for the checks every plugin runs, keeps what is its own in jobs beside it, and ends with one job that needs them all:

```yaml
name: CI

on:
  push:
    branches: [main]
  pull_request:

permissions:
  contents: read

concurrency:
  group: ci-${{ github.ref }}
  cancel-in-progress: true

jobs:
  shared:
    name: Shared CI
    permissions:
      contents: read
      pull-requests: write   # Plugin Check comments on the pull request
    uses: jwincek/shelterkit-dev/.github/workflows/ci-plugin.yml@v1.4.0
    with:
      slug: shelterkit-example
      wp-versions: '["6.9", "7.1", "7.2"]'
      unit-command: composer test:unit
      shared-profile: true
      js-lint: true
      pot-exclude: tests,vendor,node_modules,build

  # The plugin's own checks go here, as ordinary jobs.

  ci-passed:
    name: CI passed
    if: always()
    needs: [shared]
    runs-on: ubuntu-latest
    steps:
      - name: Every job passed or was skipped
        if: contains(needs.*.result, 'failure') || contains(needs.*.result, 'cancelled')
        run: exit 1
```

**Branch protection should require only "CI passed".** The checks a called workflow runs are named after the calling job, such as "Shared CI / PHPUnit (PHP 8.1, WP 6.9)", and the matrix follows the plugin's `Requires PHP` and `wp-versions`, so their names change whenever those do. A required check that never reports blocks every pull request. "CI passed" keeps its name, and fails when any job it needs failed or was cancelled. Each of the plugin's own jobs goes in its `needs:` too.

The calling job must grant `pull-requests: write`, which Plugin Check uses for its comment: a called workflow can't have more than its caller gives it.

### What it runs

| Check | What it does |
|---|---|
| PHP and WordPress versions | Reads `Requires PHP` from `<slug>.php` and works out the matrices below. A bad header or input fails here, once. |
| Shared scripts match shelterkit-dev | `bin/sync-shelterkit-dev.sh --check` |
| Shared profile matches its release | `bin/sync-shelter-profile.sh --check`, with `shared-profile: true` |
| Version consistency | `bin/versions.php check`, which also holds `wp-versions`' lowest and highest to `Requires at least` and `Tested up to` |
| PHP Coding Standards | `composer lint` |
| PHP X.Y syntax | `php -l` on every tracked PHP file, once for each PHP version from `Requires PHP` to `php-newest` |
| JS & CSS Lint | `npm ci`, `npm run lint:js` and `npm run lint:css`, with `js-lint: true` |
| PHPUnit (PHP X.Y, WP A.B) | `unit-command`, then `bin/install-wp-tests.sh`, then `integration-command`: on `Requires PHP` with every version in `wp-versions`, and on `php-newest` with the newest |
| Translation template up to date | Regenerates `languages/<slug>.pot` with the current WP-CLI and compares it, with `pot-exclude` set |
| Build and Plugin Check | `bin/build-dist.sh --zip`, keeps the zip with the run for 14 days, and runs Plugin Check on the built folder with the newest WordPress in `wp-versions` |

Testing the lowest and the newest PHP catches nearly everything, because whatever a PHP version deprecates or removes stays that way in later ones. The versions in between get `php -l`. PHPCS's PHPCompatibility doesn't cover them yet: its stable release, 9.3.5, predates PHP 8, and version 10, which knows PHP 8's changes, is still in alpha.

### Inputs

| Input | Default | |
|---|---|---|
| `slug` | (required) | Main file `<slug>.php`, build folder, text domain, `languages/<slug>.pot` |
| `wp-versions` | (required) | JSON array, from `Requires at least` to `Tested up to` |
| `php-newest` | `8.6` | The newest PHP the newest WordPress supports |
| `unit-command` | none | A suite without WordPress, run first |
| `integration-command` | `composer test:integration` | Runs against the test library and the database `wordpress_test` |
| `shared-profile` | `false` | The plugin carries a shelterkit-profile copy |
| `js-lint` | `false` | Lint JavaScript and CSS |
| `node-version` | `20` | For the lint |
| `pot-exclude` | none | `make-pot`'s `--exclude`; empty means no template is checked |
| `plugin-check-ignore-warnings` | `false` | Fail Plugin Check only on errors |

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
4. **`build-command`** (default `bin/build-dist.sh`) builds `build/<slug>/`. The workflow checks the built version, runs `php -l` on every built PHP file with `php-version`, makes `build/<slug>-<version>.zip` and keeps it with the run for 14 days.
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
| `php-version` | `8.1` | The plugins' `Requires PHP` floor; every built PHP file must parse on it |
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

### Building the package

`bin/build-dist.sh` copies the plugin into `build/<slug>/`, leaving out what `.distignore` lists, and with `--zip` packages `build/<slug>-<version>.zip`. Its last line is the version, so CI can read it with `tail -1`. It is the default `build-command` of `release-plugin.yml`.

```sh
bin/build-dist.sh         # build build/<slug>/, then check it
bin/build-dist.sh --zip   # ... and the zip
```

`.distignore` is a list of what to leave out, so it can't catch what nobody thought to list. The build must also pass these checks, and fails with every problem listed:

- **Every file is tracked by git.** No list holds for paths nobody has thought of yet. This catches untracked drafts sitting inside a shipped folder. Outside a git work tree it's skipped, with a warning.
- **Every top-level entry is on the plugin's `build-allow` list.** A tracked file that nobody added to `.distignore`, such as a new `CONTRIBUTING.md`, fails here. Adding something new to the top level becomes a decision.
- **Every PHP file refuses direct requests** with `defined( 'ABSPATH' )`, or `defined( 'WP_UNINSTALL_PLUGIN' )` in `uninstall.php`. Plugin Check flags only files with code at the top level, but WordPress.org's review asks for the guard in every file.
- **Everything on the `build-require` list is there,** along with the main file and `readme.txt`, so a `.distignore` pattern that's too broad can't ship a plugin that fatals.
- **Every `block.json` in `blocks/` is there,** since a block without one vanishes from the editor without an error.

`.DS_Store` files and `build/` itself are always left out.

Its settings sit beside the version script's in `composer.json`:

```json
"extra": {
  "shelterkit-dev": {
    "block-versions": "plugin",
    "build-allow": ["uninstall.php", "LICENSE", "assets", "blocks", "includes", "languages"],
    "build-require": ["uninstall.php", "LICENSE", "includes", "blocks"]
  }
}
```

- **`build-allow`:** the top-level files and folders the build may hold, besides the main file and `readme.txt`. Required.
- **`build-require`:** paths the build must hold, besides the main file and `readme.txt`. They can be nested, such as `languages/<slug>.pot`. Optional.

Both scripts reject a setting neither knows. It exits 0 for a good build, 1 when a check fails, and 2 when the arguments, settings or plugin header are wrong. It needs bash, git, rsync and PHP 8.1 or later (to read `composer.json`), and zip for `--zip`.

## Rules

1. **Callers pin an exact tag** (`@v1.0.0`), never `@main` or a moving tag. A change here reaches a plugin only when the plugin moves its pin. Each plugin's Dependabot already watches its GitHub Actions and proposes the new tag.
2. **A change that breaks a caller** (a removed or renamed input, a changed default) **needs a new major version.** [CHANGELOG.md](CHANGELOG.md) says what changes for a plugin that moves its pin.
3. **Nothing specific to one plugin lives here.** These stay in the plugin:
   - Pets' config validation;
   - Donations' WooCommerce setup;
   - Events' download of The Events Calendar;
   - each plugin's screenshot capture and test suites.
4. **No secrets are stored here.** The WordPress.org credentials stay in each plugin's repository and are passed in by name, not with `secrets: inherit`.
5. **Changes go through a pull request**, where CI runs actionlint and shellcheck on every workflow, and shellcheck, PHP's syntax check and the tests in [`tests/`](tests/) on the shared scripts, on PHP 8.1 and the latest PHP. Before tagging, try a change from a plugin pull request pinned to the branch's commit: its dry-run job runs the real thing.
6. **Releasing a version here:** a pull request dates its [CHANGELOG.md](CHANGELOG.md) entry. Once it's merged, tag the merge commit (`vX.Y.Z`) and publish a GitHub release whose notes are that entry, so Dependabot's pull requests in the plugins show what changed.

## Not here

`bin/sync-shelter-profile.sh` stays in ShelterKit Profile, because it's part of how the profile is copied into each plugin.

## License

GPL-2.0-or-later, like the plugins. See [LICENSE](LICENSE).
