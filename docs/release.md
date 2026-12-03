# Arclo store release

## Privacy policy

Host `docs/privacy/index.html` at a public HTTPS URL. A GitHub Pages deployment from `main` and `/docs` would serve it under `/Arclo/privacy/`. Verify the live page, then use its URL in the app build and both store listings. In a built app, open **Settings → Privacy → Read Privacy Policy** to verify the link.

## Android

The application ID is `com.shashvat.arclo`. Android treats it as a separate install from builds using `com.example.car_tracker`. Export the library from any old test install before switching packages.

Create the Play Console app and configure Play App Signing. Set `storeFile`, `storePassword`, `keyAlias`, and `keyPassword` in the ignored `android/key.properties` file using the upload key. Relative keystore paths are resolved from `android/`.

```sh
flutter build appbundle --release --dart-define=ARCLO_PRIVACY_POLICY_URL="$ARCLO_PRIVACY_POLICY_URL"
```

Complete Data Safety, content rating, and the `location` foreground-service declaration with a recording demo. Check whether the account requires a closed test before production access. Verify API 36 targeting and 16 KB compatibility in the release artifact.

## iOS

Use the App Store Connect app record for `com.shashvat.carTracker` and an authorized distribution team. Build with the privacy policy URL and validate the archive in Xcode before distributing to TestFlight.

```sh
flutter build ipa --release --dart-define=ARCLO_PRIVACY_POLICY_URL="$ARCLO_PRIVACY_POLICY_URL"
```

Complete App Privacy, age rating, export compliance, and support information. Verify the privacy manifests in the exported archive. Explain in review notes that background location serves user-started trip recordings.

## Device checks

Verify an iOS upgrade preserves existing trips, saved places, and settings while removing the live database from Files. Confirm intentional exports are still accessible. Record with the screen locked and after switching apps on both platforms. On Android 13 and later, check notification permission granted and declined, then verify recording, GPS reconnect, pause, and stop.
