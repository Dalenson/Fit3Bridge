# Fit3 Bridge

Unofficial iPhone companion for the **Samsung Galaxy Fit3 (SM-R390)**.

The Bluetooth protocol (Samsung "SAP" over BLE GATT service `0x1A1A`) is ported from
[yuriyurin/Fit3-App](https://github.com/yuriyurin/Fit3-App) (GPL-3.0-only), so this project is GPL-3.0 too.
Not affiliated with Samsung.

> **Working on this repo (human or AI agent)? Start with [`AGENTS.md`](AGENTS.md)**, then
> [`docs/STATUS.md`](docs/STATUS.md) (progress + next steps) and [`docs/PROTOCOL.md`](docs/PROTOCOL.md).

## What works / planned

| Feature | Status |
|---|---|
| Connect, handshake, first-run setup of the band | ✅ verified on the real band (web test page) |
| Notifications (test, SMS/Gmail samples) | ✅ verified on the real band |
| Incoming call **ringing** (Samsung call service) + missed call | ✅ verified on the real band |
| Time / language sync, battery | ✅ |
| Native iOS app (background connection, call alerts, Shortcuts SMS action) | ✅ installed and verified on the original owner's phone; new installations need their own signing |
| Gmail and other apps (iOS 27 notification automation → Shortcuts action) | 🧪 implemented in app, needs iPhone test and Shortcut setup |
| Steps / heart rate / oxygen / sleep → Apple Health | 🧪 experimental; needs real-band and signing tests |
| Installing new watch faces | 🔬 research (needs Bluetooth Classic, which iOS apps can't use) |
| WhatsApp messages | 🧪 iOS 27 notification automation may forward them; needs iPhone test |

## Layout

```
Fit3Kit/            Swift package: pure protocol code (no Bluetooth), testable on the Mac
  Sources/Fit3Kit/        SAMessage, SapCodec (frames/CRC/fragmenting), OOBE, battery, notifications, calls, watch faces
  Sources/Fit3KitChecks/  `swift run Fit3KitChecks` – checks against real captured packets
App/                iOS app (SwiftUI)
  BandManager.swift       CoreBluetooth + SAP session (handshake, setup, write queue, reconnect)
  CallMonitor.swift       CallKit call observer → band
  KeepAlive.swift         optional silent audio so iOS keeps the app running (for calls)
  SendToBandIntent.swift  Shortcuts action "Send to Galaxy Fit3"
  ContentView.swift       UI, scanner, protocol log, Shortcuts help
web/                Web Bluetooth test page for the Bluefy browser (https://gokularumugam.github.io/Fit3Bridge/)
docs/               STATUS.md (progress/roadmap), PROTOCOL.md (protocol reference)
project.yml         XcodeGen spec → `xcodegen generate` creates Fit3Bridge.xcodeproj
scripts/reinstall.sh  build + install onto a connected iPhone (weekly refresh)
```

## Build on GitHub and install from Windows with AltStore Classic

The GitHub Actions macOS runner compiles an **unsigned** IPA. AltStore Classic signs it with **your** Apple ID
when you install it. The `DEVELOPMENT_TEAM` in `project.yml` belongs to the original owner's Xcode setup;
AltStore does not use that value. If this is a copy of someone else's repository, publish it to a repository
you control before triggering the workflow. Do not enter an Apple password in GitHub Actions.

1. Push the project to your GitHub repository. Open **Actions → Build iOS app → Run workflow** (or push to
   `main`). Wait for a successful run. Download `Fit3Bridge.ipa` from **Releases → Latest build**. If this is
   the original repository, its release is at
   https://github.com/GokulArumugam/Fit3Bridge/releases/tag/latest. The run's `Fit3Bridge-ipa` artifact is
   another way to retrieve the same IPA.
2. On Windows, install [iTunes and iCloud from Apple, not Microsoft Store](https://faq.altstore.io/altstore-classic/how-to-install-altstore-windows),
   then [AltServer for Windows](https://altstore.io/). Launch AltServer as administrator. Connect and unlock
   the iPhone by USB, tap **Trust**, open iTunes and enable **Wi-Fi sync**. In the AltServer tray icon choose
   **Install AltStore** and select the iPhone. Use your own Apple ID for signing.
3. On the iPhone, trust the Apple ID under **Settings → General → VPN & Device Management** and enable
   **Settings → Privacy & Security → Developer Mode**. Open AltStore Classic. Transfer `Fit3Bridge.ipa` to
   the iPhone (for example with iCloud Drive), then use **My Apps → +** to select it.
4. Keep AltServer running on the same Wi-Fi network as the iPhone, or connect by USB, and refresh the apps
   in AltStore before their **7-day** expiry. A newly built IPA still needs to be installed through AltStore.

AltStore Classic uses one of the limited free-account app slots for Fit3Bridge. If an older copy was installed
with Xcode or another Apple ID, iOS may treat the AltStore-signed app as a different installation.

**Quick protocol test, no install at all:** `web/` is published to GitHub Pages by `pages.yml`.
Open `https://<you>.github.io/Fit3Bridge/` in the free **Bluefy** browser on the iPhone →
Connect → Send notification. (Foreground only – just for testing.)

## Build & install with Xcode (if you have a Mac you can use)

1. Install **Xcode** from the App Store, open it once, accept the licence, and let it install the iOS platform.
2. Xcode → Settings → Accounts → **+** → Apple ID (a free account is fine).
3. `open Fit3Bridge.xcodeproj`
4. Select the **Fit3Bridge** target → *Signing & Capabilities* → Team = *Your Name (Personal Team)*.
   Signing is already set up for the owner (Team `DX6K78B9BF`, bundle id `com.gokularumugam.fit3bridge.app`);
   forkers: change the bundle id in `project.yml`, then re-run `xcodegen generate`.
5. Plug in the iPhone, tap **Trust**, then on the iPhone:
   Settings → Privacy & Security → **Developer Mode** → On (phone restarts). If the toggle isn't there yet,
   open **Xcode → Open Developer Tool → Device Hub** with the phone attached, force-close Settings on the
   phone and replug the cable — it appears once Xcode has seen the phone.
6. Pick the iPhone as run destination and press **▶︎ Run**.
7. First launch only: iPhone Settings → General → VPN & Device Management → trust your developer certificate.

### Refresh the app (free accounts expire every 7 days)

Plug in + unlock the iPhone, then:

```
./scripts/reinstall.sh
```

It builds, signs, installs and launches automatically — no need to open Xcode. (Or just press ▶︎ in Xcode.)
If the app won't open right after installing, trust the certificate again (step 7).

## First connection

1. iPhone Settings → Bluetooth → ⓘ next to the Galaxy Fit3 → **Forget This Device**.
2. Reset the band (on the band: Settings → General → Reset) so it shows its pairing screen.
3. Open Fit3 Bridge → **Find my Galaxy Fit3** → tap the band. Accept any pairing prompt.
4. Status should go *Handshaking → Setting up → Connected*. Tap **Send test notification**.
5. If anything fails: Protocol log → share icon → send the log file.

## Automatic alerts and watch faces

The **Saúde** section shows measurements received from the band. Export to Apple Health is
optional and requires HealthKit permission; AltStore must preserve the HealthKit entitlement
when it signs the IPA. Step and calorie totals can be partial. Test this on the target iPhone
before relying on the data.

The app's **Priority of alerts** section lets you set Messages, Mail and Other apps to Alert,
Quiet or Off. In Shortcuts, the **Send to Galaxy Fit3** action accepts a title, message,
category and source app name. On iOS 27 or newer, create a notification automation for each
app you want to forward (for example Gmail or WhatsApp) and pass its notification title and
body to that action. On older iOS versions, use the Messages automation for SMS/iMessage.
The app cannot create or authorize these personal automations on your behalf. Test with a
real incoming notification on the iPhone; the in-app test button only checks the band link.

**Watch faces** lists the faces already on the band and lets you select one. Installing a new
face is not available in this iOS app: the known Fit3 transfer path uses Bluetooth Classic
RFCOMM. Do not send a face binary through the BLE notification channel.

## Regenerating the project

```
brew install xcodegen
cd ~/projects/Fit3Bridge && xcodegen generate
cd Fit3Kit && swift run Fit3KitChecks
```

