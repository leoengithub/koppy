# Koppy

Koppy is a local clipboard history app for Apple Silicon Macs running macOS 15.5 or later. It has no network code, third-party app packages, account, menu bar icon, or update service. The app was built from this source with the macOS Command Line Tools; Xcode was not needed for this local build.

## Open the app

Open `dist/Koppy.app` in Finder. Koppy shows a small panel near the pointer and keeps running after you close that panel. Press **Control–Option–V** to open it again. Click **Expand** (or press **Tab**) to browse all saved clips, search, filter by type or source app, capture a region screenshot, clear recent history, or open Settings. Settings has **Quit Koppy**.

Click a clip's star to save it as a favorite without pasting. The **Favorites** button in the compact panel shows the six newest favorites; expand the panel to browse all favorites and combine that filter with search, type, and app filters. Koppy keeps up to 50 favorites across restarts and when you clear recent history. The ordinary history limit remains 500 clips. At the favorite limit, remove a star before saving another. Deleting a favorite asks for confirmation.

## Keyboard

The panel is keyboard-first. Digits always match the rows you can see.

| Key | Compact panel | Expanded panel |
| --- | --- | --- |
| **1**–**9** | Paste row N | Paste row N (types into search while it is focused) |
| **Option+1**–**9** | Copy row N without pasting | Same |
| **Cmd+1**–**9** | Paste row N, even while typing in search | Same |
| **Return** / **Option+Return** | Paste / copy the selected clip | Same |
| **↑ ↓** | Move selection | Move selection (grid: ← → move one tile, ↑ ↓ one row) |
| **/** | Show and focus the search field | Focus the search field |
| any letter or symbol | Shows the search field, seeded with that character | Nothing until search is focused |
| **Cmd-F** | Show and focus search | Focus search |
| **Esc** | Clear search text, then hide the search field, then close | Clear search text, then leave the field, then close |
| **Tab** | Expand | Collapse (not while typing in search) |
| **Cmd-,** | Open Settings | Open Settings |
| **Delete** or **Cmd-Delete** | Delete the selected clip (not while typing in search) | Same |
| **Cmd-Z** | Undo the last delete | Same |
| **Cmd-C** | Copy the selected clip without pasting (copies selected text instead while search has a selection) | Same |

The compact panel lists the nine newest clips (or favorites). Key numbers are shown until you have pasted three times; the shortcuts keep working afterwards. Pasting a private clip by number still clears the clipboard after 30 seconds.

Deleting a clip shows an **Undo** button for six seconds; **Cmd-Z** does the same. After that the clip and its saved content are gone.

## Search

Search matches clip text and source app names. Private clips match by source app only. Every word must match. Narrow results with:

- `type:link`, `type:text`, `type:image`, `type:files` (also `links`, `images`, `file`)
- `app:Safari`, or `app:"Visual Studio Code"` for names with spaces; partial names match

For example `type:link app:Safari docs`. These combine with the Type and App filters in the expanded panel. Unknown keys such as `foo:bar` are searched as plain text.

## Themes and layout

Settings → Appearance sets the theme (System, Frost, Smoke, Linen; System is Frost in light mode and Smoke in dark mode) and the layout, list or grid, for the compact and expanded panels separately. The expanded panel groups clips under Today, Yesterday, Earlier this week, and dated headings. Koppy follows the macOS Reduce transparency and Increase contrast settings.

Selecting a clip copies it and asks macOS to paste into the app you were using. Grant Koppy **Accessibility** access in System Settings → Privacy & Security → Accessibility for automatic paste. If permission or the target app prevents paste, Koppy leaves the item on the clipboard and explains how to paste manually. Use the row context menu or compact panel's **Copy only** action when you do not want automatic paste.

Koppy can capture text, web links, images, and file references. File entries point to the original files; moving or deleting those files makes the entry unavailable for paste. Region screenshots use macOS's built-in `screencapture` tool and may require Screen Recording permission. Some apps use private clipboard formats that Koppy cannot read.

## Privacy

History stays in `~/Library/Application Support/Koppy`. Regular clips are stored as readable local payloads. Clips carrying macOS concealed or transient pasteboard markers, or copied from bundle IDs you add in Settings, are stored with AES-GCM encryption. Their key is in the local Keychain with `ThisDeviceOnly` accessibility. Sensitive previews are hidden; selecting one still copies and pastes it. When Koppy itself places a sensitive clip on the clipboard, it clears that clipboard after 30 seconds if nothing else changed it.

Detection is limited to those markers and configured source apps. An unrecognized secret can enter ordinary, unencrypted history. You can mark a saved clip sensitive from its context menu. Koppy does not scan clipboard text to guess whether it is a password.

The local `.app` is signed ad hoc, not notarized for redistribution. The build pins its code requirement to the bundle ID so rebuilds keep the Accessibility grant; after the first build with this change, remove Koppy from the Accessibility list (−) and add it again once. The build makes no downloads.

## Releases

Every push to `main` runs `.github/workflows/release.yml` on a macOS 15 runner: it runs the checks, builds the app with `scripts/build-app.sh`, and publishes a GitHub release with `Koppy-<version>.zip` and its SHA-256. The version is the latest `v*` tag with the minor bumped (`v0.1.0`, `v0.2.0`, …), stamped into `Info.plist` during the build only; the build number is the workflow run number. To change the major, push a tag such as `v1.0.0`; the next release is then `v1.1.0`. Pull requests run the same build without publishing.

The release build is ad hoc signed, not notarized, so after unzipping a download run `xattr -dr com.apple.quarantine Koppy.app` once before opening it.

## Build and checks

With the macOS Command Line Tools already installed:

```sh
swift run --disable-automatic-resolution KoppyCoreChecks
./scripts/build-app.sh
```

The checks cover encrypted storage, masked search, search syntax, day sections, quick-pick numbering, layered Esc, arrow navigation, delete undo, reload, deduplication, favorites, retention, clearing, migration of existing history, and refusing a damaged or unsafe history index. The app bundle is written to `dist/Koppy.app`. The icon is included in `Resources/Koppy.icns`. `scripts/create-icon.py` regenerates it, plus `Resources/Assets/` (1024 px icon, monochrome template glyph, README banner), if the locally installed Pillow and `iconutil` are available. Colors come from the Smoke theme.

Swift Package Manager keeps intermediate compiler output in `.build`, which is substantially larger than the final app. Do not delete `.build` while a build is running.
