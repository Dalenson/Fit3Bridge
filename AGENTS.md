# Fit3Bridge development guide

Fit3Bridge is an unofficial iOS companion for the Galaxy Fit3. Read `README.md`,
`docs/STATUS.md`, and `docs/PROTOCOL.md` before changing the app or protocol.

## Layout

- `App/`: SwiftUI app, Bluetooth manager, call observer, and Shortcuts action.
- `Fit3Kit/`: pure Swift protocol codecs and packet checks.
- `web/`: Bluefy protocol test page and JavaScript packet checks.
- `project.yml`: XcodeGen project definition.
- `.github/workflows/build.yml`: unsigned IPA build and release.

## Checks

- `node web/fit3.test.mjs`
- `cd Fit3Kit && swift run Fit3KitChecks`
- `xcodegen generate` after adding or removing Swift files.
- Build with Xcode on a macOS runner before distributing an IPA.

## Conventions

- Keep `Fit3Kit` independent of CoreBluetooth and UIKit.
- Keep protocol changes in both the Swift and JavaScript implementations.
- Add packet checks for protocol changes, using captured vectors when possible.
- Do not commit personal identifiers, credentials, device logs, or decompiled vendor code.
- The iOS app cannot create personal Shortcuts automations for the user; describe setup
  in the app and test incoming notifications on the target iPhone.
- Selecting existing watch faces uses BLE. The documented new-face transfer uses
  Bluetooth Classic RFCOMM; do not claim that new-face installation works on iOS.

