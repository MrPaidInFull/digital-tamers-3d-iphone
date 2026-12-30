# Digital Tamers 3D — iPhone app

An unsigned iPhone app that runs the **Digital Tamers 3D** web game offline.
The app is a small native wrapper (Swift + WKWebView). It starts a loopback-only
web server for the files in `www/` and opens the game at `http://127.0.0.1:<port>/`.
The game files in the IPA are the same files as the public web preview.

- iOS 17 or later, arm64 (iPhone).
- Portrait and landscape.
- Offline. Progress is saved in the app's own storage.
- Fan-made, not an official product. Digimon names and designs belong to
  Bandai / Toei Animation. Digital Tamers 2 belongs to DragonRod Games.

## Build (GitHub Actions, macOS)

The workflow `.github/workflows/ios.yml` runs on a GitHub-hosted macOS runner:

1. Downloads the game files (`index.html`, `style.css`, `game.js`, `stage.js`,
   `models.js`, `models/*.js`, `icon.png`, `vendor/`) from the public web
   preview (`GAME_URL` in the workflow) into `www/`, and checks each file
   against a pinned SHA-256 hash. If the web build changes, the hash check
   stops the build until the hashes in the workflow are updated.
   It also makes the 1024x1024 app icon (`AppIcon1024.png`) from `www/icon.png` with `sips`.
2. Installs XcodeGen (if it is not already on the runner) and generates `DigitalTamers3D.xcodeproj` from `project.yml`.
3. Builds `DigitalTamers3D.app` unsigned with `xcodebuild -sdk iphoneos`.
4. Packages `Payload/DigitalTamers3D.app` into `DigitalTamers3D-iPhone.ipa`.
5. Uploads the IPA as a workflow artifact and replaces the asset in the `ipa-build` release.

Push to `main` or start the workflow by hand (Actions > iOS IPA > Run workflow).

## Install on an iPhone (free Apple ID)

1. On a Windows PC or Mac, install iTunes (from apple.com) and Sideloadly (sideloadly.io).
2. Connect the iPhone with a USB cable and tap "Trust This Computer".
3. Drag `DigitalTamers3D-iPhone.ipa` into Sideloadly.
4. Click the gear icon: set Signing Mode to "Apple ID Sideload" and click OK.
5. Type your Apple ID and password. Type the 6-digit code if Apple sends one.
6. On the iPhone: Settings > General > VPN & Device Management > tap your Apple ID > Trust.
7. If iOS asks: Settings > Privacy & Security > Developer Mode > on > Restart.
8. Open "Digital Tamers 3D".

A free Apple ID signs the app for 7 days. After that, install it again to renew.
You can have at most 3 apps signed with a free Apple ID at one time.

## Files

- `project.yml` — XcodeGen project description (target `DigitalTamers3D`, Info.plist keys, folder reference `www`).
- `Sources/AppDelegate.swift` — app entry point and supported orientations.
- `Sources/LocalServer.swift` — loopback HTTP server for `www/` (ports 47473-47492).
- `Sources/WebViewController.swift` — full-screen WKWebView, no zoom, no scroll, status label, reload after a web process crash.
- `Assets.xcassets/AppIcon.appiconset/` — app icon set; the 1024x1024 PNG is made from `www/icon.png` by the workflow.
- `Assets.xcassets/LaunchBackground.colorset/` — navy launch screen color (no white flash).
- `www/` — not in git; the workflow downloads it from the web preview and checks the hashes.
- `.github/workflows/ios.yml` — download, build, package and release workflow.

## Release

- IPA download: https://github.com/MrPaidInFull/digital-tamers-3d-iphone/releases/download/ipa-build/DigitalTamers3D-iPhone.ipa
- Web preview: https://digital-tamers-3d-gtm3bc-preview.freebuff.site
