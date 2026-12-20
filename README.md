# ShelterKit Dev

Shared development tooling for the ShelterKit WordPress plugins ([Pets](https://github.com/jwincek/shelterkit-pets), [Donations](https://github.com/jwincek/shelterkit-donations), [Events](https://github.com/jwincek/shelterkit-events)), [ShelterKit Profile](https://github.com/jwincek/shelterkit-profile) and the [ShelterKit theme](https://github.com/jwincek/shelterkit-theme): their CI and release workflows and the scripts those run.

Nothing here ships to a site.

## What's here

| File | What it is |
|---|---|
| [`.github/workflows/release-plugin.yml`](.github/workflows/release-plugin.yml) | The release steps every plugin shares: tag checks, build, zip, GitHub release, WordPress.org deploy. |

More is planned in [jwincek/shelterkit-profile#16](https://github.com/jwincek/shelterkit-profile/issues/16): shared CI jobs, and scripts such as `install-wp-tests.sh`. Three questions there are still open:
- **Scripts:** as a Composer development package, or as synced copies?
- **Test matrix:** one set of PHP and WordPress versions for every plugin?
- **Version numbers:** Pets' bumper, the Donations and Events checker, or both?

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

## Rules

1. **Callers pin an exact tag** (`@v1.0.0`), never `@main` or a moving tag. A change here reaches a plugin only when the plugin moves its pin. Each plugin's Dependabot already watches its GitHub Actions and proposes the new tag.
2. **A change that breaks a caller** (a removed or renamed input, a changed default) **needs a new major version.** [CHANGELOG.md](CHANGELOG.md) says what changes for a plugin that moves its pin.
3. **Nothing specific to one plugin lives here.** These stay in the plugin:
   - Pets' config validation;
   - Donations' WooCommerce setup;
   - Events' download of The Events Calendar;
   - each plugin's screenshot capture and test suites.
4. **No secrets are stored here.** The WordPress.org credentials stay in each plugin's repository and are passed in by name, not with `secrets: inherit`.
5. **Changes go through a pull request**, where CI runs actionlint and shellcheck on every workflow. Before tagging, try a change from a plugin pull request pinned to the branch's commit: its dry-run job runs the real thing.
6. **Releasing a version here:** a pull request dates its [CHANGELOG.md](CHANGELOG.md) entry. Once it's merged, tag the merge commit (`vX.Y.Z`) and publish a GitHub release whose notes are that entry, so Dependabot's pull requests in the plugins show what changed.

## Not here

`bin/sync-shelter-profile.sh` stays in ShelterKit Profile, because it's part of how the profile is copied into each plugin.

## License

GPL-2.0-or-later, like the plugins. See [LICENSE](LICENSE).
