# Fit3Bridge status

Updated 2026-12-17. This file records project progress without device or account identifiers.

## Verified

- The Swift protocol checks and JavaScript packet checks pass in CI.
- GitHub Actions builds an unsigned iOS IPA from the fork.
- On an iPad test device, the app connected to a real Galaxy Fit3. The test
  notification and test call buttons produced alerts on the band.
- The original project tested BLE setup, battery, time sync, call alerts,
  and background reconnection on an iPhone.

## Implemented, awaiting iPhone test

- Real incoming calls through CallKit. The optional background setting plays
  silent audio and may use more battery.
- A Shortcuts action sends messages to the band. It supports a source-app
  label and Alert / Quiet / Off controls for Messages, Mail, and Other apps.
- Selection among watch faces already installed on the band.
- Experimental Health capability exchange, on-demand `REQUEST_DATA`, large-data
  chunk reception, step intervals and vital record parsing.
- An opt-in Apple Health export for steps, active calories, walking distance, heart rate,
  oxygen saturation, and sleep. It requires the HealthKit entitlement when signing.
- On iOS 27 or newer, a Shortcuts notification automation can trigger the
  action for a selected app. Older iOS versions need app-specific triggers,
  such as Messages or Apple Mail. The user's exact iOS version is not yet known.

## Next tests

1. Build this update in CI and install it on the target iPhone through AltStore.
2. Connect the band and test a real incoming call with the phone locked.
3. Configure a Shortcuts automation for Messages, then test a real SMS or
   iMessage. If the phone runs iOS 27, also test Gmail and another app's
   notification trigger.
4. Try changing an installed watch face and verify that the band confirms it.
5. Observe background reconnection and battery use over a full day.
6. Grant Apple Health access and compare a full day of Fit3 measurements with the app and
   Health. Check duplicate records after reconnecting.

## Limits

- Installing a new watch face is unresolved. The known file transfer path
  uses Bluetooth Classic RFCOMM, which this iOS app does not expose.
- Health parsing has not been verified on this user's band. The dashboard's step and
  calorie totals are partial and reset when the app restarts. Sleep stages and full
  historical sync are not supported yet. Media controls are still research work.
- The first iPad install showed zero measurements. The revised request sequence is
  awaiting device testing. AltStore signing on that iPad omitted the HealthKit
  entitlement, so Apple Health export failed despite the entitlement in the CI IPA.
- Calls from the band cannot be declined by this iOS app; its call observer
  does not provide the caller's name.
- A free Apple ID requires refreshing AltStore-installed apps about every
  seven days.

