#!/usr/bin/env php
<?php
/**
 * Check, or set, every place a ShelterKit plugin records its version, and
 * check that the requirements it states agree with each other and with CI.
 *
 * Shared by the ShelterKit plugins. The canonical copy lives in
 * https://github.com/jwincek/shelterkit-dev; plugins carry the copy from the
 * release their workflows pin, unchanged. Change it there.
 *
 * Usage:
 *   bin/versions.php check                 # everything agrees
 *   bin/versions.php check v1.2.0          # ... and the release tag matches
 *   bin/versions.php set 1.2.0             # write 1.2.0 everywhere it can, then check
 *   bin/versions.php set 1.2.0 --dry-run   # say what set would change
 *   bin/versions.php set 1.2.0 --date=2027-01-15
 *
 * The plugin header's Version is the source of truth, and must equal:
 *   - the version constant: the main file's one string constant ending in _VERSION;
 *   - readme.txt's Stable tag, which decides what WordPress.org serves;
 *   - package.json, and package-lock.json in both places it repeats it;
 *   - every block.json, if the plugin keeps block versions in step (see below);
 *   - the release tag of every git:directory resource in .wordpress-org/blueprints/;
 *   - the .pot file's Project-Id-Version;
 *   - CHANGELOG.md's newest release heading, and its link reference if it keeps them.
 * readme.txt's changelog must have a section for it, and no *.asset.php may
 * hard-code a version string, which would never change on release.
 *
 * Requirements: Requires at least and Requires PHP must agree between the
 * plugin header and readme.txt, and Requires PHP with composer.json's PHP
 * constraint and platform. The WordPress versions the workflows test must
 * run from Requires at least to Tested up to, and Plugin Check (wp-version)
 * must run on Tested up to. The workflows name them as wp: in a matrix, as
 * wp-version: for Plugin Check, or as ci-plugin.yml's wp-versions: input.
 *
 * set writes every version above, and turns CHANGELOG.md's "## [Unreleased]"
 * into the new version and date. The readme.txt changelog section is left to
 * a person, and so are the .pot file's strings: regenerate it if they changed.
 *
 * Settings, in composer.json under "extra": { "shelterkit-dev": { ... } }:
 *   "block-versions": "plugin" or "own". Required if the plugin has a block.json.
 *       "plugin": every block's version is the plugin's, so each release busts
 *       the blocks' asset caches. "own": each block keeps its own version.
 *   "version-constant": the constant's name, if the main file defines more
 *       than one string constant ending in _VERSION.
 */

declare( strict_types = 1 );

const SKIP_DIRS = array( '.git', 'vendor', 'node_modules', 'build' );

$root = dirname( __DIR__ );

/**
 * Print to stderr and exit 2: the arguments or settings are wrong, not the versions.
 */
function usage_error( string $message ): never {
	fwrite( STDERR, "versions: {$message}\n" );
	exit( 2 );
}

function rel( string $path ): string {
	global $root;
	return ltrim( substr( $path, strlen( $root ) ), '/' );
}

function read( string $path ): ?string {
	return is_file( $path ) ? (string) file_get_contents( $path ) : null;
}

/** 7.1.0 and 7.1 are the same release; wordpress.org names a .0 release X.Y. */
function norm( string $version ): string {
	return preg_replace( '/^(\d+\.\d+)\.0$/', '$1', $version ) ?? $version;
}

/** Files under $dir whose name matches $pattern, skipping SKIP_DIRS. */
function find_files( string $dir, string $pattern ): array {
	if ( ! is_dir( $dir ) ) {
		return array();
	}
	$found = array();
	$items = scandir( $dir ) ?: array();
	sort( $items );
	foreach ( $items as $item ) {
		if ( '.' === $item || '..' === $item || in_array( $item, SKIP_DIRS, true ) ) {
			continue;
		}
		$path = $dir . '/' . $item;
		if ( is_dir( $path ) && ! is_link( $path ) ) {
			array_push( $found, ...find_files( $path, $pattern ) );
		} elseif ( is_file( $path ) && preg_match( $pattern, $item ) ) {
			$found[] = $path;
		}
	}
	return $found;
}

// --- arguments -----------------------------------------------------------------

$args    = array_slice( $argv, 1 );
$command = array_shift( $args ) ?? '';
$dry_run = false;
$date    = gmdate( 'Y-m-d' );
$dated   = false;
$operand = null;

foreach ( $args as $arg ) {
	if ( '--dry-run' === $arg ) {
		$dry_run = true;
	} elseif ( str_starts_with( $arg, '--date=' ) ) {
		$date  = substr( $arg, 7 );
		$dated = true;
		preg_match( '/^\d{4}-\d{2}-\d{2}$/', $date ) || usage_error( "--date wants YYYY-MM-DD, not '{$date}'." );
	} elseif ( null === $operand && ! str_starts_with( $arg, '--' ) ) {
		$operand = $arg;
	} else {
		usage_error( "unexpected argument '{$arg}'." );
	}
}

if ( 'check' === $command ) {
	( $dry_run || $dated ) && usage_error( '--dry-run and --date go with set.' );
	if ( null !== $operand && ! preg_match( '/^v\d+\.\d+\.\d+$/', $operand ) ) {
		usage_error( "the release tag must look like v1.2.0, not '{$operand}'." );
	}
} elseif ( 'set' === $command ) {
	null === $operand && usage_error( 'set needs a version, such as 1.2.0.' );
	preg_match( '/^\d+\.\d+\.\d+$/', $operand ) || usage_error( "the version must look like 1.2.0, not '{$operand}'." );
} else {
	usage_error( 'usage: bin/versions.php check [vX.Y.Z] | set X.Y.Z [--dry-run] [--date=YYYY-MM-DD]' );
}

// --- the plugin ------------------------------------------------------------------

// The main file is the one with a Plugin Name header, never the directory's
// name: CI checks out into a folder named after the repository.
$main = null;
foreach ( glob( $root . '/*.php' ) ?: array() as $candidate ) {
	$head = (string) file_get_contents( $candidate, false, null, 0, 8192 );
	if ( preg_match( '/^[ \t\/*#@]*Plugin Name:[ \t]*\S/mi', $head ) ) {
		null === $main || usage_error( 'more than one file has a Plugin Name header.' );
		$main = $candidate;
	}
}
null === $main && usage_error( 'no PHP file in ' . $root . ' has a Plugin Name header.' );

$composer = json_decode( read( $root . '/composer.json' ) ?? '{}', true );
is_array( $composer ) || usage_error( 'composer.json is not valid JSON.' );
$settings = $composer['extra']['shelterkit-dev'] ?? array();
is_array( $settings ) || usage_error( 'extra.shelterkit-dev in composer.json must be an object.' );
foreach ( array_keys( $settings ) as $key ) {
	// build-allow and build-require are bin/build-dist.sh's.
	in_array( $key, array( 'block-versions', 'version-constant', 'build-allow', 'build-require' ), true )
		|| usage_error( "unknown setting extra.shelterkit-dev.{$key} in composer.json." );
}

$block_files = find_files( $root . '/blocks', '/^block\.json$/' );
$block_mode  = $settings['block-versions'] ?? null;
if ( null !== $block_mode && ! in_array( $block_mode, array( 'plugin', 'own' ), true ) ) {
	usage_error( 'extra.shelterkit-dev.block-versions must be "plugin" or "own".' );
}
if ( $block_files && null === $block_mode ) {
	usage_error( 'this plugin has block.json files: set extra.shelterkit-dev.block-versions in composer.json to "plugin" (every block carries the plugin version) or "own".' );
}

// The version constant: named in the settings, or the one string constant
// ending in _VERSION. An integer such as a database version doesn't count.
$main_src = (string) read( $main );
preg_match_all( '/define\(\s*[\'"]([A-Z0-9_]+_VERSION)[\'"]\s*,\s*[\'"]([^\'"]*)[\'"]\s*\)/', $main_src, $m );
$constant = $settings['version-constant'] ?? null;
if ( null === $constant ) {
	if ( count( $m[1] ) > 1 ) {
		usage_error( basename( $main ) . ' defines ' . implode( ', ', $m[1] ) . ': set extra.shelterkit-dev.version-constant in composer.json to the one holding the plugin version.' );
	}
	$constant = $m[1][0] ?? null;
} elseif ( ! in_array( $constant, $m[1], true ) ) {
	usage_error( basename( $main ) . " defines no string constant {$constant}." );
}

// --- reading -------------------------------------------------------------------------

function header_field( string $src, string $field ): ?string {
	$head = substr( $src, 0, 8192 );
	if ( preg_match( '/^[ \t\/*#@]*' . preg_quote( $field, '/' ) . ':[ \t]*(.*)$/mi', $head, $mm ) ) {
		$value = trim( preg_replace( '/\s*(?:\*\/|\?>).*$/', '', $mm[1] ) ?? '' );
		return '' === $value ? null : $value;
	}
	return null;
}

/** A field from readme.txt's header, the lines before its first "== " section. */
function readme_field( string $readme, string $field ): ?string {
	$head = preg_split( '/^==[^=]/m', $readme, 2 )[0];
	if ( preg_match( '/^' . preg_quote( $field, '/' ) . ':[ \t]*(\S.*?)\s*$/mi', $head, $mm ) ) {
		return $mm[1];
	}
	return null;
}

/** Every git:directory resource in a decoded blueprint. */
function blueprint_resources( mixed $node ): array {
	if ( ! is_array( $node ) ) {
		return array();
	}
	$found = ( 'git:directory' === ( $node['resource'] ?? null ) ) ? array( $node ) : array();
	foreach ( $node as $child ) {
		array_push( $found, ...blueprint_resources( $child ) );
	}
	return $found;
}

$readme_path    = $root . '/readme.txt';
$changelog_path = $root . '/CHANGELOG.md';
$pot_files      = glob( $root . '/languages/*.pot' ) ?: array();
$blueprints     = glob( $root . '/.wordpress-org/blueprints/*.json' ) ?: array();

// --- set -------------------------------------------------------------------------------

/**
 * Replace in a file: $pattern's first capture group is kept, the rest of the
 * match becomes $value. Returns whether the file changed; null if nothing matched.
 */
function replace_in( string $path, string $pattern, string $value, int $limit = 1 ): ?bool {
	global $dry_run;
	$src = read( $path );
	if ( null === $src ) {
		return null;
	}
	$out = preg_replace_callback( $pattern, static fn( $mm ) => $mm[1] . $value . ( $mm[2] ?? '' ), $src, $limit, $count );
	if ( null === $out || 0 === $count ) {
		return null;
	}
	if ( $out === $src ) {
		return false;
	}
	if ( ! $dry_run ) {
		file_put_contents( $path, $out );
	}
	return true;
}

if ( 'set' === $command ) {
	$new     = $operand;
	$current = header_field( $main_src, 'Version' );
	if ( null !== $current && preg_match( '/^\d+(\.\d+)*$/', $current ) && version_compare( $new, $current, '<' ) ) {
		usage_error( "{$new} is lower than the current version, {$current}." );
	}

	$changed  = array();
	$problems = array();
	$set      = static function ( string $path, string $pattern, string $value, string $label, int $limit = 1, bool $required = true ) use ( &$changed, &$problems ): void {
		$result = replace_in( $path, $pattern, $value, $limit );
		if ( true === $result ) {
			$changed[] = rel( $path ) . " ({$label})";
		} elseif ( null === $result && $required ) {
			$problems[] = "found no {$label} to set in " . rel( $path );
		}
	};

	$set( $main, '/^([ \t\/*#@]*Version:[ \t]*)[^\s*]+()/mi', $new, 'header' );
	if ( null !== $constant ) {
		$set( $main, '/(define\(\s*[\'"]' . preg_quote( $constant, '/' ) . '[\'"]\s*,\s*[\'"])[^\'"]*([\'"])/', $new, $constant );
	}
	$set( $readme_path, '/^(Stable tag:[ \t]*)\S+()/mi', $new, 'Stable tag' );
	if ( is_file( $root . '/package.json' ) ) {
		$set( $root . '/package.json', '/("version"\s*:\s*")[^"]*(")/', $new, 'version' );
	}
	if ( is_file( $root . '/package-lock.json' ) ) {
		$set( $root . '/package-lock.json', '/("version"\s*:\s*")[^"]*(")/', $new, 'version' );
		$set( $root . '/package-lock.json', '/("packages"\s*:\s*\{\s*""\s*:\s*\{[^{}]*?"version"\s*:\s*")[^"]*(")/', $new, 'root package version', 1, false );
	}
	if ( 'plugin' === $block_mode ) {
		foreach ( $block_files as $file ) {
			$set( $file, '/("version"\s*:\s*")[^"]*(")/', $new, 'version' );
		}
	}
	foreach ( $blueprints as $file ) {
		if ( blueprint_resources( json_decode( (string) read( $file ), true ) ) ) {
			$set( $file, '/("ref"\s*:\s*"v)[^"]*(")/', $new, 'release tag', -1 );
		}
	}
	foreach ( $pot_files as $file ) {
		$set( $file, '/^("Project-Id-Version: [^"\n]*?)\d+\.\d+(?:\.\d+)?((?:\\\\n)?"\s*)$/m', $new, 'Project-Id-Version' );
	}

	// The changelog: "## [Unreleased]" becomes this release, unless it already has a heading.
	$changelog = read( $changelog_path );
	if ( null !== $changelog && ! preg_match( '/^## \[' . preg_quote( $new, '/' ) . '\]/m', $changelog ) ) {
		if ( preg_match( '/^## \[Unreleased\][^\n]*$/m', $changelog ) ) {
			$out = preg_replace( '/^## \[Unreleased\][^\n]*$/m', "## [{$new}] - {$date}", $changelog, 1 );
			// Keep a Changelog's link references, if the file keeps them.
			if ( preg_match( '/^\[Unreleased\]:\s*(\S+)\/compare\/v([^.\s]+(?:\.[^.\s]+)*)\.\.\.HEAD\s*$/m', $out, $lm ) ) {
				$out = preg_replace(
					'/^\[Unreleased\]:.*$/m',
					"[Unreleased]: {$lm[1]}/compare/v{$new}...HEAD\n[{$new}]: {$lm[1]}/compare/v{$lm[2]}...v{$new}",
					$out,
					1
				);
			}
			if ( ! $dry_run ) {
				file_put_contents( $changelog_path, $out );
			}
			$changed[] = 'CHANGELOG.md (## [Unreleased] is now ## [' . $new . '] - ' . $date . ')';
		} else {
			$problems[] = "CHANGELOG.md has no \"## [Unreleased]\" section to make {$new} from: write its entry by hand";
		}
	}

	$prefix = $dry_run ? 'Would set' : 'Set';
	if ( $changed ) {
		echo "{$prefix} {$new} in:\n";
		foreach ( $changed as $line ) {
			echo "  {$line}\n";
		}
	} else {
		echo "Everything already says {$new}.\n";
	}
	foreach ( $problems as $line ) {
		echo "  ! {$line}\n";
	}
	if ( $dry_run ) {
		exit( $problems ? 1 : 0 );
	}

	$readme = read( $readme_path );
	echo "\nBy hand:\n";
	if ( null === $readme || ! preg_match( '/^= ' . preg_quote( $new, '/' ) . ' =/m', $readme ) ) {
		echo "  - readme.txt: add a \"= {$new} =\" section to the changelog.\n";
	}
	if ( $pot_files ) {
		echo "  - Regenerate the .pot if any strings changed (wp i18n make-pot).\n";
	}
	echo "  - Review the diff.\n\n";

	$main_src = (string) read( $main );
	$tag      = null;
	if ( $problems ) {
		$exit_after_check = 1;
	}
} else {
	$tag = $operand;
}

// --- check -------------------------------------------------------------------------

$fail = 0;
$ok   = static function ( string $line ): void {
	echo "  ok    {$line}\n";
};
$err  = static function ( string $line ) use ( &$fail ): void {
	echo "  FAIL  {$line}\n";
	$fail = 1;
};
$note = static function ( string $line ): void {
	echo "  note  {$line}\n";
};

$version = header_field( $main_src, 'Version' );
echo 'Plugin version: ' . ( $version ?? '(none)' ) . "\n\n";

if ( null === $version || ! preg_match( '/^\d+\.\d+\.\d+$/', $version ) ) {
	$err( basename( $main ) . "'s Version header must look like 1.2.0, not '" . ( $version ?? '' ) . "'" );
	$version = (string) $version;
}

// Each place that records the version.
$agree = static function ( string $where, ?string $found ) use ( $version, $ok, $err ): void {
	if ( $found === $version ) {
		$ok( "{$where} says {$version}" );
	} else {
		$err( "{$where} says " . ( $found ?? 'nothing' ) . ", but the plugin header says {$version}" );
	}
};

if ( null === $constant ) {
	$note( basename( $main ) . ' defines no string constant ending in _VERSION' );
} else {
	preg_match( '/define\(\s*[\'"]' . preg_quote( $constant, '/' ) . '[\'"]\s*,\s*[\'"]([^\'"]*)[\'"]/', $main_src, $cm );
	$agree( $constant, $cm[1] ?? null );
}

$readme = read( $readme_path );
if ( null === $readme ) {
	$err( 'there is no readme.txt' );
	$readme = '';
}
$agree( "readme.txt's Stable tag", readme_field( $readme, 'Stable tag' ) );

foreach ( array( 'package.json', 'package-lock.json' ) as $name ) {
	$src = read( $root . '/' . $name );
	if ( null === $src ) {
		continue;
	}
	$json = json_decode( $src, true );
	if ( ! is_array( $json ) ) {
		$err( "{$name} is not valid JSON" );
		continue;
	}
	$agree( $name, isset( $json['version'] ) ? (string) $json['version'] : null );
	if ( 'package-lock.json' === $name && isset( $json['packages'][''] ) ) {
		$agree( 'package-lock.json\'s packages[""]', isset( $json['packages']['']['version'] ) ? (string) $json['packages']['']['version'] : null );
	}
}

if ( 'plugin' === $block_mode ) {
	$wrong = 0;
	foreach ( $block_files as $file ) {
		$json  = json_decode( (string) read( $file ), true );
		$found = is_array( $json ) && isset( $json['version'] ) ? (string) $json['version'] : null;
		if ( $found !== $version ) {
			$err( rel( $file ) . ' says ' . ( $found ?? 'nothing' ) . ", but the plugin header says {$version}" );
			++$wrong;
		}
	}
	if ( 0 === $wrong ) {
		$ok( 'every block.json (' . count( $block_files ) . ") says {$version}" );
	}
} elseif ( 'own' === $block_mode ) {
	$note( 'block.json versions are the blocks\' own (block-versions: own), so not checked' );
}

foreach ( $blueprints as $file ) {
	$json = json_decode( (string) read( $file ), true );
	if ( ! is_array( $json ) ) {
		$err( rel( $file ) . ' is not valid JSON' );
		continue;
	}
	foreach ( blueprint_resources( $json ) as $resource ) {
		$where = rel( $file ) . "'s ref for " . ( $resource['path'] ?? '/' );
		$ref   = (string) ( $resource['ref'] ?? '' );
		if ( 'tag' !== ( $resource['refType'] ?? null ) || ! str_starts_with( $ref, 'v' ) ) {
			$err( "{$where} must be a release tag (\"ref\": \"v{$version}\", \"refType\": \"tag\")" );
		} else {
			$agree( $where, substr( $ref, 1 ) );
		}
	}
}

foreach ( $pot_files as $file ) {
	$found = preg_match( '/^"Project-Id-Version: [^"\n]*?(\d+\.\d+(?:\.\d+)?)(?:\\\\n)?"\s*$/m', (string) read( $file ), $pm ) ? $pm[1] : null;
	$agree( rel( $file ) . "'s Project-Id-Version", $found );
}

$changelog = read( $changelog_path );
if ( null !== $changelog ) {
	$found = preg_match( '/^## \[(\d[^\]]*)\]/m', $changelog, $hm ) ? $hm[1] : null;
	$agree( "CHANGELOG.md's newest release heading", $found );
	if ( preg_match( '/^\[Unreleased\]:/m', $changelog ) ) {
		if ( preg_match( '/^\[' . preg_quote( $version, '/' ) . '\]:\s*\S/m', $changelog ) ) {
			$ok( "CHANGELOG.md has a link reference for {$version}" );
		} else {
			$err( "CHANGELOG.md keeps link references, but has none for [{$version}]" );
		}
	}
}

$readme_changelog = preg_split( '/^== Changelog ==\s*$/m', $readme, 2 )[1] ?? '';
$readme_changelog = preg_split( '/^==[^=]/m', $readme_changelog, 2 )[0];
if ( preg_match( '/^= ' . preg_quote( $version, '/' ) . ' =/m', $readme_changelog ) ) {
	$ok( "readme.txt's changelog has a section for {$version}" );
} else {
	$err( "readme.txt's changelog has no \"= {$version} =\" section" );
}

// A literal version in an .asset.php wins over block.json's and never changes on release.
$assets = find_files( $root, '/\.asset\.php$/' );
$literal = 0;
foreach ( $assets as $file ) {
	if ( preg_match( '/[\'"]version[\'"]\s*=>\s*[\'"][^\'"]*[\'"]/', (string) read( $file ) ) ) {
		$err( rel( $file ) . " hard-codes its 'version', so its script URL won't change on release: use " . ( $constant ?? 'the version constant' ) );
		++$literal;
	}
}
if ( $assets && 0 === $literal ) {
	$ok( 'no *.asset.php hard-codes a version (' . count( $assets ) . ' checked)' );
}

// --- requirements ---------------------------------------------------------------------

$header_wp  = header_field( $main_src, 'Requires at least' );
$readme_wp  = readme_field( $readme, 'Requires at least' );
$header_php = header_field( $main_src, 'Requires PHP' );
$readme_php = readme_field( $readme, 'Requires PHP' );
$tested     = readme_field( $readme, 'Tested up to' );

foreach ( array( array( 'Requires at least', $header_wp, $readme_wp ), array( 'Requires PHP', $header_php, $readme_php ) ) as [ $field, $in_header, $in_readme ] ) {
	if ( null === $in_header || null === $in_readme ) {
		$err( "'{$field}' must be in both the plugin header (" . ( $in_header ?? 'missing' ) . ') and readme.txt (' . ( $in_readme ?? 'missing' ) . ')' );
	} elseif ( norm( $in_header ) === norm( $in_readme ) ) {
		$ok( "'{$field}' agrees: {$in_header}" );
	} else {
		$err( "'{$field}': the plugin header says {$in_header}, readme.txt says {$in_readme}" );
	}
}
null === $tested && $err( 'readme.txt has no "Tested up to"' );

// Composer's PHP constraint and platform decide what the lock file resolves
// against. Above Requires PHP, CI installs packages the plugin's floor can't run.
if ( null !== $header_php ) {
	$constraint = $composer['require']['php'] ?? null;
	if ( null !== $constraint ) {
		$floor = preg_match( '/(\d+\.\d+(?:\.\d+)?)/', (string) $constraint, $fm ) ? norm( $fm[1] ) : null;
		if ( $floor === norm( $header_php ) ) {
			$ok( "composer.json requires PHP {$constraint}, from 'Requires PHP'" );
		} else {
			$err( "composer.json requires PHP {$constraint}, but 'Requires PHP' is {$header_php}" );
		}
	}
	$platform = $composer['config']['platform']['php'] ?? null;
	if ( null !== $platform ) {
		if ( norm( (string) $platform ) === norm( $header_php ) ) {
			$ok( "composer.json's platform PHP is {$platform}, 'Requires PHP'" );
		} else {
			$err( "composer.json's platform PHP is {$platform}, but 'Requires PHP' is {$header_php}" );
		}
	}
}

// The readme's WordPress range is a claim: the workflows' test matrices back it.
$wp_versions     = array();
$plugin_check_wp = array();
foreach ( array_merge( glob( $root . '/.github/workflows/*.yml' ) ?: array(), glob( $root . '/.github/workflows/*.yaml' ) ?: array() ) as $file ) {
	foreach ( preg_split( '/\R/', (string) read( $file ) ) as $line ) {
		if ( preg_match( '/^\s*#/', $line ) ) {
			continue;
		}
		preg_match_all( '/\bwp(-versions?)?:\s*(\[[^\]]*\]|\'[^\']*\'|"[^"]*"|\d[\d.]*)/', $line, $lm, PREG_SET_ORDER );
		foreach ( $lm as $match ) {
			preg_match_all( '/\d+\.\d+(?:\.\d+)?/', $match[2], $vm );
			foreach ( $vm[0] as $v ) {
				$wp_versions[] = norm( $v );
				if ( '-version' === $match[1] ) {
					$plugin_check_wp[] = norm( $v );
				}
			}
		}
	}
}
if ( ! $wp_versions ) {
	$note( 'no WordPress versions found in .github/workflows, so the readme\'s range is not checked against CI' );
} elseif ( null !== $readme_wp && null !== $tested ) {
	usort( $wp_versions, 'version_compare' );
	$lowest  = $wp_versions[0];
	$highest = end( $wp_versions );
	if ( $lowest === norm( $readme_wp ) ) {
		$ok( "CI tests WordPress {$lowest}, 'Requires at least'" );
	} else {
		$err( "CI's lowest WordPress is {$lowest}, but 'Requires at least' is {$readme_wp}" );
	}
	if ( $highest === norm( $tested ) ) {
		$ok( "CI tests WordPress {$highest}, 'Tested up to'" );
	} else {
		$err( "CI's highest WordPress is {$highest}, but 'Tested up to' is {$tested}" );
	}
	foreach ( array_unique( $plugin_check_wp ) as $v ) {
		if ( $v === norm( $tested ) ) {
			$ok( "Plugin Check runs on WordPress {$v}, 'Tested up to'" );
		} else {
			$err( "Plugin Check runs on WordPress {$v}, but 'Tested up to' is {$tested}" );
		}
	}
}

// --- the release tag --------------------------------------------------------------------

if ( null !== $tag ) {
	if ( "v{$version}" === $tag ) {
		$ok( "the release tag {$tag} matches" );
	} else {
		$err( "the release tag is {$tag}, but the plugin header says {$version}" );
	}
}

echo "\n";
if ( $fail ) {
	echo 'Version metadata is inconsistent.' . ( 'set' === $command ? '' : " To change the version everywhere it can, run bin/versions.php set X.Y.Z." ) . "\n";
	exit( 1 );
}
echo "All version metadata is consistent.\n";
exit( $exit_after_check ?? 0 );
