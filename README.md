# Koppy

Koppy is a local clipboard history app for Apple Silicon Macs running macOS 15.5 or later. It has no network code, third-party app packages, account, menu bar icon, or update service. The app was built from this source with the macOS Command Line Tools; Xcode was not needed for this local build.

## Open the app

Open `dist/Koppy.app` in Finder. Koppy shows a small panel near the pointer and keeps running after you close that panel. Press **Control–Option–V** to open it again. Click **Expand** to browse all saved clips, search, filter by type or source app, capture a region screenshot, clear recent history, or open Settings. Settings has **Quit Koppy**.

Click a clip's star to save it as a favorite without pasting. The **Favorites** button in the compact panel shows the six newest favorites; expand the panel to browse all favorites and combine that filter with search, type, and app filters. Koppy keeps up to 50 favorites across restarts and when you clear recent history. The ordinary history limit remains 500 clips. At the favorite limit, remove a star before saving another. Deleting a favorite asks for confirmation.

Selecting a clip copies it and asks macOS to paste into the app you were using. Grant Koppy **Accessibility** access in System Settings → Privacy & Security → Accessibility for automatic paste. If permission or the target app prevents paste, Koppy leaves the item on the clipboard and explains how to paste manually. Use the row context menu or compact panel's **Copy only** action when you do not want automatic paste.

Koppy can capture text, web links, images, and file references. File entries point to the original files; moving or deleting those files makes the entry unavailable for paste. Region screenshots use macOS's built-in `screencapture` tool and may require Screen Recording permission. Some apps use private clipboard formats that Koppy cannot read.

## Privacy

History stays in `~/Library/Application Support/Koppy`. Regular clips are stored as readable local payloads. Clips carrying macOS concealed or transient pasteboard markers, or copied from bundle IDs you add in Settings, are stored with AES-GCM encryption. Their key is in the local Keychain with `ThisDeviceOnly` accessibility. Sensitive previews are hidden; selecting one still copies and pastes it. When Koppy itself places a sensitive clip on the clipboard, it clears that clipboard after 30 seconds if nothing else changed it.

Detection is limited to those markers and configured source apps. An unrecognized secret can enter ordinary, unencrypted history. You can mark a saved clip sensitive from its context menu. Koppy does not scan clipboard text to guess whether it is a password.

The local `.app` is signed ad hoc, not notarized for redistribution. Rebuilding it may require granting Accessibility permission again. The build makes no downloads.

## Build and checks

With the macOS Command Line Tools already installed:

```sh
swift run --disable-automatic-resolution KoppyCoreChecks
./scripts/build-app.sh
```

The checks cover encrypted storage, masked search, reload, deduplication, favorites, retention, clearing, migration of existing history, and refusing a damaged or unsafe history index. The app bundle is written to `dist/Koppy.app`. The icon is included in `Resources/Koppy.icns`; `scripts/create-icon.py` regenerates it if the locally installed Pillow and `iconutil` are available.

Swift Package Manager keeps intermediate compiler output in `.build`, which is substantially larger than the final app. Do not delete `.build` while a build is running.
