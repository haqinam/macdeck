# MacDeck

Control your Mac from an iPhone, iPhone Duo, iPad or Android phone. You see the Mac's screen, move its pointer, type, switch apps and change its volume, brightness and windows. Connections go over [Tailscale](https://tailscale.com), so it works away from home without opening ports on your router.

| Folder | What it is |
| --- | --- |
| `mac-agent/` | The Mac app. It sits in the menu bar, streams the screen and carries out input. macOS 13 or later. |
| `apps/ios/` | The iPhone and iPad app. iOS or iPadOS 26 or later. |
| `apps/android/` | The Android app, for phones, tablets and foldables. Android 9 or later. |
| `web-client/` | A web app the Mac serves, for any other device. It also has files and a terminal, which the iOS app doesn't. |
| `demo-server/` | A pretend Mac, for working on the clients without a real one. |

## Install the Mac app

You need Apple's command line tools (`xcode-select --install`) and Tailscale, signed in on both the Mac and your device.

```bash
git clone https://github.com/haqinam/macdeck.git ~/macdeck
~/macdeck/scripts/install-mac.sh
```

The script builds the app, puts it in `~/Applications/MacDeck.app`, asks Tailscale to serve it over HTTPS inside your tailnet, and opens it. HTTPS also needs MagicDNS and HTTPS certificates turned on in Tailscale's [DNS settings](https://login.tailscale.com/admin/dns). The iOS app can work without HTTPS.

When MacDeck opens, allow **Screen Recording** and **Accessibility**. macOS may ask you to quit and reopen it.

The app opens at login and keeps a plugged-in Mac from sleeping. Both can be turned off under **Settings** in its menu. **Update MacDeck** there pulls `main` into `~/macdeck`, rebuilds and reopens.

## Pair a device

1. Turn on Tailscale on the device.
2. On the Mac, click MacDeck in the menu bar. It shows a QR code and a six-digit code.
3. In the iPhone or iPad app, tap **Scan Code**. If the Mac doesn't answer, tap **Enter Address Instead** and type its `100.x.x.x` address, which Tailscale's menu shows, and the six digits.

For the web app, open the link from **Copy Link** in a browser, then add it to your Home Screen.

Each code works once. To remove a device, click **Remove** next to it on the Mac.

## The iPhone and iPad app

Open `apps/ios/MacDeck.xcodeproj` in Xcode 27.1 or later, choose your device and run. To send it to TestFlight, see [docs/TESTFLIGHT.md](docs/TESTFLIGHT.md).

## The Android app

Native Kotlin and Compose, for Android 9 and later, in `apps/android`. It lays itself out for phones, tablets and foldables, and speaks the same protocol as the iPhone app. Open the folder in Android Studio, or build it there with:

```bash
./gradlew testDebugUnitTest
./gradlew assembleRelease -PincludesEverything=true   # a copy for testers, fully unlocked
```

Tester copies are signed with your debug key. Keep using the same key, or Android won't install one over another and the pairing is lost. Without `includesEverything`, the app is free for 3 days and then needs the one-time unlock from Google Play.

For Google Play, `./gradlew bundleRelease -PuploadKey=<file>` signs the bundle with the upload key named in that properties file. Neither belongs in the repository.

"Try a Sample Mac" on the first screen opens a pretend Mac that runs inside the app (`sample/`), for people and reviewers without MacDeck on a Mac.

## Development

```bash
swift test --package-path mac-agent     # Mac app tests, on a Mac
node demo-server/test.mjs               # protocol tests, on any system
node demo-server/server.mjs             # pretend Mac at http://127.0.0.1:9455
```

Run the iOS tests with the `MacDeck` scheme in Xcode. The demo server needs Node 22 or later and Python 3 with Pillow. Its code is `246810` unless you set `MACDECK_PIN`.

The demo server runs terminal commands for real and listens on every network interface. Use it only on a network you trust.

[docs/ASK_YOUR_MAC.md](docs/ASK_YOUR_MAC.md) sets up tasks you describe in words. [docs/PROTOCOL.md](docs/PROTOCOL.md) describes how clients and the Mac talk. `apps/icon/make.py` draws the icons.

## Security

- **A paired device has full control of your Mac account.** Its token allows input, clipboard, file access and shell commands. Tokens don't expire. If you lose a device, click **Remove** on the Mac.
- **Tailscale does the encrypting.** By default the Mac app accepts connections only from Tailscale and from the Mac itself, if Tailscale is running. If it isn't, connections from your local network are accepted, unencrypted. **Allow Wi-Fi without Tailscale** in Settings sets this either way.
- **Your Tailscale access rules apply.** Any device they let reach the Mac can try to pair. Eight wrong codes from one address block that address for five minutes, and twenty wrong codes in total replace the code. Devices using the HTTPS address count as one address.
- **Anyone who can connect can read** `/api/health`, which gives the Mac's name and addresses without pairing.
- **Pause stops control, not viewing.** While paused, the Mac refuses input, system actions and commands. Paired devices still get the screen, clipboard and files. To cut a device off, remove it or quit MacDeck.
- **Where tokens are kept:** the iOS app uses the Keychain, limited to that device. The Mac uses `~/Library/Application Support/MacDeck/sessions.json`, readable only by your account. The web app uses the browser's local storage.
