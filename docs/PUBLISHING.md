# Publishing to Google Play and the App Store

Everything that can be prepared ahead is in this repo:
- **Builds:** every GitHub release automatically gets a signed Android `.apk` (to sideload) and `.aab` (for Google Play), built by `.github/workflows/build.yml`. The iPhone build is compiled and tested in the same workflow.
- **Store material:** the listing text and privacy answers are in [store/listing.md](../store/listing.md). The icons and Play feature graphic are in [store/](../store), and the privacy policy is [PRIVACY.md](../PRIVACY.md).

What's left needs your own developer accounts.

## Google Play

1. **Create a developer account** at https://play.google.com/console. It costs $25 once, plus an identity check.
   - New *personal* accounts must run a **closed test with at least 12 testers for 14 days** before Google allows a production release. Organization accounts skip this.
2. **Create app:** name "ShutterShuttle", free, app (not game).
3. **App signing:** keep **Google Play App Signing** on (the default).
   - The `.aab` from the releases page is signed with this repo's *upload key*. Its password is in the repo's GitHub secrets, and the owner keeps the key file.
4. **Store listing:** paste from `store/listing.md`, then upload:
   - `store/icon-512.png` as the app icon;
   - `store/feature-graphic.png` as the feature graphic;
   - phone screenshots from `store/screenshots/`.
5. **App content:** answer the questions using the "Google Play: Data safety" section of `store/listing.md`. Use the privacy policy URL given there.
6. **Release:** Testing → Closed testing (or Production) → Create release → upload `ShutterShuttle.aab` from the latest GitHub release → Review → Roll out.

Package name: `io.github.jonathanedressel.shuttershuttle`.

## App Store (iPhone)

1. **Join the Apple Developer Program** at https://developer.apple.com/programs/ ($99 a year).
2. **Register the app:** in App Store Connect → Apps → **+**.
   - Bundle ID: `io.github.jonathanedressel.shuttershuttle`.
   - Name: "ShutterShuttle".
3. **On a Mac with Xcode,** in this repo:
   - Run `flutter build ipa --release`. The first time, open `ios/Runner.xcworkspace` in Xcode → Runner → Signing & Capabilities → pick your team.
   - Upload `build/ios/ipa/*.ipa` with the **Transporter** app (or `xcrun altool`).
4. **App Privacy:** choose **Data Not Collected**.
5. **Listing:** paste the text from `store/listing.md`, and add screenshots (6.9" and 6.5" iPhone).
6. **App Review notes:** use the text in `store/listing.md`. The reviewer needs the desktop app to pair with, and those notes explain how to get it.
7. **TestFlight first:** builds appear there about 15 minutes after uploading, for you and up to 10,000 testers. Then submit for review.

## Version numbers

`pubspec.yaml` → `version: 1.0.0+1`. Raise the part after `+` for every store upload.
