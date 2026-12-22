<p align="center"><img src="store/icon-512.png" width="120" alt="ShutterShuttle logo"></p>

<h1 align="center">ShutterShuttle for iPhone & Android</h1>

<p align="center"><b>Back up your phone's photos and videos to your own PC, over your Wi-Fi.</b><br>
No cloud. No account. No tracking. Free and open source.</p>

The phone app for [ShutterShuttle](https://github.com/JonathanEDressel/ShutterShuttle), the desktop app that puts your photos in a folder on your Windows, Mac or Linux computer. It does everything the ShutterShuttle web page does, plus **automatic backup**: new photos go to your PC by themselves whenever you're on its Wi-Fi.

One Flutter codebase builds both the iPhone and the Android app.

<p align="center">
  <img src="store/screenshots/android-2-home.png" width="200" alt="Home screen">
  <img src="store/screenshots/android-3-done.png" width="200" alt="All backed up">
  <img src="store/screenshots/android-1-pair.png" width="200" alt="Pairing with your PC">
</p>

## What it does

- **Back up everything.** Your whole camera roll goes to your PC, oldest first, even 20,000 photos. No selecting. Photos already on the PC are skipped (it checks with the PC), and each photo is recorded the moment it's safe, so a backup that's interrupted picks up where it stopped.
- **Automatic backup.** Turn it on once. On Android it runs about every 15 minutes while you're on Wi-Fi. It keeps working after you swipe the app away. On iPhone, iOS decides when background apps may run (often overnight while charging), and won't run it at all if you swipe the app away; opening the app always backs up straight away.
- **Full quality.** Original files with their dates (and, on Android, their location data).
- **Keeps going through dropouts.** If Wi-Fi blips or your PC disappears for a moment, the backup waits for it (up to 90 seconds), then carries on. An upload that stalls is restarted.
- **Tells you when it's done.** A notification says how many photos were backed up, including after an automatic backup in the background.
- **Quick setup guide.** A short walkthrough with pictures shows where everything is (Settings → How it works).
- **Choose photos.** Send a handful whenever you like.
- **From your PC.** Save photos and files your PC shares into your library, and copy text it sends.
- **Send text.** Send a note or a link to your PC.
- **Finds your PC by itself.** Pair once with the QR code. If your PC's address changes, the app finds it again on the network.

## How to use it

1. Install [ShutterShuttle on your computer](https://github.com/JonathanEDressel/ShutterShuttle/releases/latest) (0.9.0 or newer) and open it.
2. Install the app on your phone (see below), open it and tap **Scan the QR code**.
3. Tap **Back up now**, and turn on **Back up automatically** if you like.

Your phone and PC need to be on the same Wi-Fi.

## Install

- **Android:** download `ShutterShuttle.apk` from the [latest release](https://github.com/JonathanEDressel/ShutterShuttle-Mobile/releases/latest) and open it (allow installing from your browser when asked). Google Play listing: coming soon.
- **iPhone:** App Store listing coming soon. iPhone apps can only be installed through Apple, so until then you can build it yourself with Xcode (see below).

## Privacy

ShutterShuttle doesn't collect anything. No analytics, no ads, no crash reporting, no servers. Your photos go from your phone straight to your own computer and nowhere else. See [PRIVACY.md](PRIVACY.md).

Security: the app only sends the access key from the QR code to a computer that first proves it knows that key (an HMAC challenge), so it never hands the key to some other device that happens to have your PC's old address on another network. Traffic on your Wi-Fi is plain HTTP, like the desktop app's basic web page: fine at home, but don't use it on untrusted public Wi-Fi.

## How it works

| | |
| --- | --- |
| `lib/src/pc_client.dart` | Pairing, the `/hello` challenge, finding the PC with Bonjour/mDNS (`_shuttershuttle._tcp`), and the desktop app's HTTP API (`/check`, `/upload`, `/outbox`, `/get`, `/saved`, `/text`) |
| `lib/src/backup.dart` | The backup: lists the library oldest first, skips what's done, checks with the PC, streams each original, 2 at a time |
| `lib/src/background.dart` | Automatic backup: Android WorkManager, iOS BGTaskScheduler (refresh + processing tasks) |
| `lib/src/store.dart` | Settings and the per-PC "already backed up" list, kept on the phone |
| `lib/src/ui/` | The screens: pairing, home, choose photos, settings |
| `integration_test/app_test.dart` | End-to-end test against the real desktop server (`tool/test_server.py`) |

## Build it yourself

Needs [Flutter](https://docs.flutter.dev/get-started/install) 3.50 or newer.

```sh
flutter pub get
flutter run                      # on a connected phone or emulator
flutter build apk --release      # Android
flutter build ios --release      # iPhone (on a Mac with Xcode)
```

Run the end-to-end test (Android emulator shown; the emulator reaches the PC at 10.0.2.2):

```sh
python tool/test_server.py --desktop ../ShutterShuttle --port 8931 --key e2ekey --folder out --events events.jsonl
flutter test integration_test/app_test.dart -d emulator-5554 --dart-define=PAIR_LINK=http://10.0.2.2:8931/?k=e2ekey
```

Grant the photo permission while it waits: `adb shell pm grant io.github.jonathanedressel.shuttershuttle android.permission.READ_MEDIA_IMAGES`.

Publishing to Google Play and the App Store: see [docs/PUBLISHING.md](docs/PUBLISHING.md).

## License

MIT
