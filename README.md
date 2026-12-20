# ShelterKit Dev

Shared development tooling for the ShelterKit WordPress plugins ([Pets](https://github.com/jwincek/shelterkit-pets), [Donations](https://github.com/jwincek/shelterkit-donations), [Events](https://github.com/jwincek/shelterkit-events)), [ShelterKit Profile](https://github.com/jwincek/shelterkit-profile) and the [ShelterKit theme](https://github.com/jwincek/shelterkit-theme): their CI and release workflows and the scripts those run.

Nothing here ships to a site.

## Status

Empty so far. What goes in, and how it is delivered, is being decided in [jwincek/shelterkit-profile#16](https://github.com/jwincek/shelterkit-profile/issues/16):

- **Workflows:** reusable workflows (`on: workflow_call`) that each repository calls from its own `ci.yml` and `release.yml`.
- **Scripts:** as a Composer development package, or as copies kept in step by a sync script.
- **Test matrix:** one set of PHP and WordPress versions for every plugin.
- **Version numbers:** one approach, either Pets' bumper or the Donations and Events checker.

The release steps come first, because a mistake there reaches WordPress.org.

## Rules

These are proposed, and settled with the first release.

1. **Callers pin a tag** (`@v1`, or an exact `@v1.2.0`), never `@main`. A change here then reaches a repository only when that repository moves its pin.
2. **A change to a workflow's inputs that breaks a caller needs a new major tag.**
3. **Nothing specific to one plugin lives here.** These stay in the plugin:
   - Pets' config validation;
   - Donations' WooCommerce setup;
   - Events' download of The Events Calendar;
   - each plugin's screenshot capture.
4. **No secrets are stored here.** The WordPress.org deploy credentials stay in each plugin's repository and are passed in by the caller.

## Not here

`bin/sync-shelter-profile.sh` stays in ShelterKit Profile, because it is part of how the profile is copied into each plugin.

## License

GPL-2.0-or-later, like the plugins. See [LICENSE](LICENSE).
