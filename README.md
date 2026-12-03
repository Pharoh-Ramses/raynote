# Glasses Recorder

Android recorder for Ray-Ban Meta glasses. v0.1.0 captures the glasses microphone through Meta Wearables DAT, saves a WAV, and plays it back. There is no transcription or summary.

Package name: `glasses_recorder`. Android application id: `com.ramses.glasses_recorder`.

The phone stores the file. The glasses are the microphone. DAT audio is a beta add-on to the camera stream, so the app starts a camera session and ignores the video texture. Meta supports that audio only on development and beta release channels.

## What you need

- Flutter stable
- Pixel 10 Pro XL, USB debugging on
- Ray-Ban Meta Gen 3 (this setup was written for device RB Meta 00LZ) paired in the Meta AI app, Developer Mode on
- Meta AI app 300.0.0.34.163 or newer, glasses DAT 1.1.0.6.0
- A Wearables Developer Center app whose Camera and Microphone permissions are approved

## APPLICATION_ID

There is one config value. Edit `android/gradle.properties`:

```properties
mwdatApplicationId=REPLACE_WITH_WEARABLES_APPLICATION_ID
```

Replace `REPLACE_WITH_WEARABLES_APPLICATION_ID` with the application id from the [Wearables Developer Center](https://wearables.developer.meta.com/devcenter). That property is the only copy. `android/app/build.gradle.kts` reads it into the manifest placeholder `${mwdatApplicationId}`, which `android/app/src/main/AndroidManifest.xml` publishes as:

```xml
<meta-data
    android:name="com.meta.wearable.mwdat.APPLICATION_ID"
    android:value="${mwdatApplicationId}" />
```

Developer Mode accepts `0` here (`flutter_meta_wearables_dat` README). The committed value is a placeholder so a build is not silently treated as a Developer Mode app.

A registered app that is not in Developer Mode also needs its client token. Add this next to the application id meta-data, using the token from the same Developer Center app:

```xml
<meta-data
    android:name="com.meta.wearable.mwdat.CLIENT_TOKEN"
    android:value="YOUR_CLIENT_TOKEN" />
```

## App signature

Debug builds, including CI, are signed with the committed keystore `android/debug.keystore`. The alias is `androiddebugkey` and both passwords are `android` (the usual Android debug credentials).

Wearables Developer Center project **Raud**, package `com.ramses.glasses_recorder`. The **App signature** field wants the certificate SHA-256 as base64url with the padding removed:

```
FjXRq3ykF8cG377u_DniPC8R0bQgi1TmwsVEDpDh4kA
```

## Deep link

Meta AI returns to the app with the scheme `glassesrecorder`. The intent filter is on `MainActivity` in `android/app/src/main/AndroidManifest.xml`. Register that same scheme on the Developer Center app. `app_links` forwards the callback to `MetaWearablesDat.handleUrl`.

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
3. The red **● Recording** bar stays up and the timer runs. Ask the people around you before you record. This is not a silent recorder.
4. Speak, tap **Stop**. The WAV is in the app documents directory and appears in the list. Play it or delete it.

### Glasses microphone, not the phone microphone

DAT audio does not use the phone mic or Bluetooth HFP. After a recording plays back, confirm the glasses were the source: cover the phone microphone, or set the phone aside, record again, and compare. Speech should still be clear when you talk to the glasses and should drop off when you talk only into the covered phone.

## Limits

- Tuned for the wearer's voice, not a far room.
- The phone has to stay nearby and paired.
- No "Hey Meta" trigger. Start and stop are buttons in the app.
- Frames are PCM16 little-endian, mono, 16 kHz, written off the UI isolate. The RIFF sizes are filled in when recording stops.
- `com.meta.wearable.mwdat.ANALYTICS_OPT_OUT` is true, which also turns off DAT crash reporting (DAT 1.1 combined flag).
