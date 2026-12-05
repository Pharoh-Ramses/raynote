# RayNote

Plaud-style Android recorder and AI note companion for Ray-Ban Meta glasses. Captures the glasses microphone through Meta Wearables DAT, saves a WAV, plays it back with a waveform scrubber, and transcribes/summarizes notes via OpenAI, Groq, Gemini, or any OpenAI-compatible endpoint.

Package name: `glasses_recorder`. Android application id: `com.ramses.raynote`.

The phone stores the file. The glasses are the microphone. DAT audio is a beta add-on to the camera stream, so the app starts a camera session and ignores the video texture. Meta supports that audio only on development and beta release channels.

## What you need

- Flutter stable
- Pixel 10 Pro XL, USB debugging on
- Ray-Ban Meta Gen 3 (this setup was written for device RB Meta 00LZ) paired in the Meta AI app, Developer Mode on
- Meta AI app 300.0.0.34.163 or newer, glasses DAT 1.1.0.6.0
- A Wearables Developer Center app whose Camera and Microphone permissions are approved

## Meta Wearables credentials

Put your credentials from the [Wearables Developer Center](https://wearables.developer.meta.com/devcenter) in gitignored `android/local.properties`:

```properties
mwdatApplicationId=YOUR_WEARABLES_APPLICATION_ID
mwdatClientToken=YOUR_WEARABLES_CLIENT_TOKEN
```

`android/app/build.gradle.kts` reads both values from `android/local.properties` first (falling back to `0` in `android/gradle.properties` for Developer Mode and CI builds) and injects them into `android/app/src/main/AndroidManifest.xml` as `com.meta.wearable.mwdat.APPLICATION_ID` and `com.meta.wearable.mwdat.CLIENT_TOKEN`.

## Google Play release builds

Create a release upload keystore (keep it backed up outside git) and add gitignored `android/key.properties`:

```properties
storeFile=raynote-upload.jks
storePassword=YOUR_STORE_PASSWORD
keyAlias=upload
keyPassword=YOUR_KEY_PASSWORD
```

Then build the Play Store bundle:

```bash
flutter build appbundle --release
```

After enrolling in Google Play App Signing, convert the Play App Signing SHA-256 fingerprint to base64url (without `=`) and paste it into Meta Wearables Developer Center → Configuration → Android → **App signature**.

## Deep link

Meta AI returns to the app with the scheme `raynote` (and legacy `glassesrecorder`). The intent filter is on `MainActivity` in `android/app/src/main/AndroidManifest.xml`. `app_links` forwards the callback to `MetaWearablesDat.handleUrl`.

## Run on the Pixel 10 Pro XL

```bash
flutter pub get
flutter devices
flutter run
```

Or install a debug APK:

```bash
flutter build apk --debug
adb install -r build/app/outputs/flutter-apk/app-debug.apk
```

On the phone:

1. Tap **Connect glasses**. Android Bluetooth permission is requested first, then Meta AI opens for DAT registration. Approve it and return to this app.
2. Tap **Record**. The app calls `requestAndroidPermissions`, then `requestCameraPermission`, then `requestMicrophonePermission`. If the microphone prompt is denied, capture does not start and the screen says so. Camera denial also blocks capture, because DAT audio only flows while a camera stream is active.
3. The red **● Recording** bar stays up and the timer runs. Android shows a persistent **RayNote is recording** notification with **Stop**. The first time, allow notifications. Ask the people around you before you record. This is not a silent recorder.
4. Speak, tap **Stop** (or the notification action). The WAV is in the app documents directory and appears in the list. Play it or delete it.

### Phone locked or app in the background

DAT stops the glasses stream when the app is no longer visible unless background streaming was enabled first. RayNote enables it when recording starts, while the app is still in the foreground. The plugin then runs a `connectedDevice` foreground service and a partial wake lock until stop. Audio frames still arrive on the DAT stream and the WAV is still written on its background isolate. That service type is Meta's contract for this link. It is not a `microphone` service, and the app does not request a battery-optimization exemption.

Lock the phone, switch apps, or leave RayNote. Recording continues until you tap Stop, or until you swipe RayNote away (that ends the session).

Manual check on the Pixel 10 Pro XL:

1. Connect the glasses, tap **Record**, and allow notifications if asked.
2. Confirm the ongoing notification and its **Stop** action.
3. Lock the phone for 5 minutes while talking to the glasses now and then. Leave a few seconds of silence between phrases so a gap would be obvious.
4. Unlock, tap **Stop**, and play the note. The timer should cover the locked interval and the audio should be one continuous take, with no cut at the moment of locking.
5. Record again, press Home for a minute, return, and stop. Same expectation.
6. Record again and tap **Stop** on the notification while the phone is locked. Unlock and confirm the note was saved.

### Glasses microphone, not the phone microphone

DAT audio does not use the phone mic or Bluetooth HFP. After a recording plays back, confirm the glasses were the source: cover the phone microphone, or set the phone aside, record again, and compare. Speech should still be clear when you talk to the glasses and should drop off when you talk only into the covered phone.

## Limits

- Tuned for the wearer's voice, not a far room.
- The phone has to stay nearby and paired. It can be locked, and RayNote can be in the background. Swiping the app away ends the recording.
- No battery-optimization exemption. The foreground service and partial wake lock cover a locked screen.
- No "Hey Meta" trigger. Start and stop are buttons in the app.
- Frames are PCM16 little-endian, mono, 16 kHz, written off the UI isolate. The RIFF sizes are filled in when recording stops.
- `com.meta.wearable.mwdat.ANALYTICS_OPT_OUT` is true, which also turns off DAT crash reporting (DAT 1.1 combined flag).
