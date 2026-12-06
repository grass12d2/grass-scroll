# Build Scripts

This directory contains the build automation scripts for Grass Scroll.

## Scripts

### `build_universal.sh`
Builds a universal binary that works on both Intel and Apple Silicon Macs.
The build fails if Grass Scroll or its login helper contains a local home-folder path.

**Usage:**
```bash
./scripts/build_universal.sh CODE_SIGNING_ALLOWED=NO
```

**Output:** `build/universal/Grass Scroll.app`

For an Xcode-managed signed build, pass your team as `DEVELOPMENT_TEAM=YOUR_TEAM_ID` in place of `CODE_SIGNING_ALLOWED=NO`.

### `create_dmg_from_app.sh`
Creates an ad hoc signed DMG for local testing from a built Grass Scroll.app.

**Usage:**
```bash
./scripts/create_dmg_from_app.sh "/path/to/Grass Scroll.app"
```

**Output** uses the built app’s version, for example `GrassScroll-v2.0.0-Xcode.dmg`.

## Quick Start

```bash
# Build universal app
./scripts/build_universal.sh CODE_SIGNING_ALLOWED=NO

# Create a DMG for local testing
./scripts/create_dmg_from_app.sh "build/universal/Grass Scroll.app"
```

For a public release, package the Developer ID-signed app with its signature intact, then notarize and staple the final DMG.

## install_local.sh

Builds Grass Scroll, signs it ad hoc for this Mac, quits the running copy, installs it in `/Applications` and opens it.

```bash
./scripts/install_local.sh
```

The signature's designated requirement is the bundle ID rather than the code's hash, so the Accessibility permission stays granted when you rebuild and reinstall.
