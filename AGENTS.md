# AGENTS.md

How coding agents should work on ShelterKit Dev. The [README](README.md) says what each workflow and script does and how a plugin uses it; this file covers what is easy to get wrong when changing them.

## What reaches the plugins

ShelterKit Pets, Donations and Events use this repository in two ways, and a change reaches a plugin only when that plugin moves to a new release:

- **`.github/workflows/ci-plugin.yml`** is called by each plugin's `ci.yml`, and **`.github/workflows/release-plugin.yml`** by its `release.yml`, each pinned to an exact tag. A renamed or removed job in `ci-plugin.yml` renames a check in every plugin, which is why the plugins' branch protection should require only their own "CI passed" job.
- **Everything in `bin/`** is copied byte for byte into each plugin's own `bin/` by `bin/sync-shelterkit-dev.sh`, from the release the plugin's workflows pin. The plugin's CI fails if a copy differs, including its executable bit.

So:

- **Nothing specific to one plugin, or to one site, goes in `bin/` or the workflow.** The plugins are public and installed by many shelters. A plugin's own needs go in that plugin, through an input or a setting.
- **No secrets, here or in a test.** The WordPress.org credentials stay in each plugin's repository and are passed in by name.
- **Every file in `bin/` is shared.** The sync copies all of them, so a helper only this repository uses goes in `tests/`.
- **Every file in `bin/` carries the shared notice**, with this line exactly as it is, because the sync recognises a copy by it:

  ```
  https://github.com/jwincek/shelterkit-dev; plugins carry the copy from the
  ```

  `tests/test-sync.sh` fails without it.

## Compatibility

- **Bash 3.2,** the version macOS ships at `/bin/bash`, for every shell script. That rules out `mapfile`, associative arrays, `${var,,}` and `;&`, and under `set -u` an empty array's `"${array[@]}"` is an error in 3.2. The tests run on 3.2 locally and bash 5 in CI, so run them on a Mac too when a shell script changes.
- **macOS and Linux tools differ.** `sed -i` takes different arguments (use `perl -pi -e` or a temporary file), and so do `stat` and `date`; recent macOS ships openrsync as `rsync`. Prefer what behaves the same on both.
- **PHP 8.1,** the plugins' `Requires PHP`, for `bin/versions.php` and any PHP that `bin/build-dist.sh` runs. CI runs the tests on 8.1 and on the latest PHP, and `tests/test-versions.sh` fails on any PHP warning or deprecation.
- **No new dependencies.** The scripts use bash, git, curl, perl, rsync, zip, tar and PHP, and `bin/install-wp-tests.sh` the MySQL client, so they run on a laptop and in any CI job with nothing more installed. They can't use Composer packages or WordPress. The plugins keep `bin/` out of their coding-standards scan and their build, so WordPress's coding standards don't apply here.

## Settings

Plugins set the scripts' options in `composer.json`, under `extra.shelterkit-dev`. Each script rejects a setting it doesn't know, so `bin/versions.php` and `bin/build-dist.sh` must know the same list, and `tests/test-build-dist.sh` fails if they don't. A new setting goes into both lists, the README and a test.

## Checking a change

Before opening a pull request:

```sh
shellcheck bin/*.sh tests/*.sh        # CI fails on any finding, style notes included
php -l bin/versions.php
tests/test-sync.sh
tests/test-check-screenshots.sh
tests/test-ci-plugin.sh               # needs jq and Ruby, as GitHub's runners and macOS have
tests/test-versions.sh
tests/test-build-dist.sh
```

- **shellcheck** is often not installed locally, but CI's is. A `# shellcheck disable=` needs a comment saying why, on the line above.
- **Each test script** builds a sample plugin in a temporary folder and needs no network. Add a test for new behaviour.
- **Break the changed script on purpose** and see a test fail. A test that still passes against broken code tests nothing.
- **Try the change on the real plugins before releasing.** In a scratch clone of each plugin, run `SHELTERKIT_DEV_SOURCE=/path/to/this/checkout bin/sync-shelterkit-dev.sh`, then the script. For `bin/build-dist.sh`, compare the built files with what the plugin built before. A plugin pull request can also run `bin/sync-shelterkit-dev.sh <full commit SHA>` of this branch, which pins its workflows to that commit, so its CI and release dry run use the real thing.
- **actionlint** checks the workflows in CI.

## Versions and the changelog

- **Plugins pin exact tags,** never `@main`, and Dependabot proposes newer ones.
- **A change that breaks a plugin needs a new major version:** a removed or renamed workflow input or setting, or a changed default. A stricter check isn't one by itself, because each plugin takes up a release in a pull request whose CI shows what fails, but the changelog must say what plugins have to fix.
- **A pull request that changes what plugins get adds its entry under `## [Unreleased]` in [CHANGELOG.md](CHANGELOG.md),** written for a plugin maintainer: what changes when a plugin moves its pin, and what the plugin has to do. Changes only to this repository's tests, CI or docs need no entry.

## Releasing

A person merges pull requests and decides when to release. Agents prepare both, and don't merge.

Put every `@` word in backticks in commit messages, changelog entries (each becomes a release's notes), pull request descriptions, issues and comments. That includes docblock tags such as `@since` and `@param`. GitHub links a bare one to the account of that name, and in a pull request, issue or comment notifies that person.

1. A pull request renames `## [Unreleased]` to `## [X.Y.Z] - YYYY-MM-DD`, and nothing else.
2. Once it's merged, tag the merge commit and publish the release, with the entry as its notes:

   ```sh
   git tag -a vX.Y.Z -m "ShelterKit Dev X.Y.Z" <merge commit>
   git push origin vX.Y.Z
   gh release create vX.Y.Z --verify-tag --title "X.Y.Z" --notes-file <the entry>
   ```

3. In each plugin, a pull request runs `bin/sync-shelterkit-dev.sh vX.Y.Z`, which copies the scripts and moves the pins, and adds whatever settings, docs and changelog entry the release needs. Its "Shared scripts match shelterkit-dev" job and its release dry run check the result.

## Markdown

Don't hard-wrap Markdown in this repository: a paragraph is one line.
