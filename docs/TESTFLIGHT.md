# TestFlight

`scripts/testflight.sh` builds the iPhone and iPad app and uploads it. Run it with `--help` for its options. Uploads don't publish anything: people you haven't invited can't get the app.

## Once, before the first upload

You need Xcode 27.1 or later and an Apple Developer Program membership in team `446XQ84FJC`.

1. Sign in at Xcode > Settings > Accounts.
2. Run `scripts/testflight.sh --archive-only`. This registers the bundle ID with Apple if it's new. If it says the team has no devices, connect an iPhone or iPad, select it in Xcode, and run the script again.
3. Create the app by hand in [App Store Connect](https://appstoreconnect.apple.com/apps). The script can't do this, and uploads fail without it.
   - Click **+**, then **New App**.
   - Platform: iOS. Bundle ID: `com.roamresilient.macdeck`.
   - Name: must be unique on the App Store, so "MacDeck" may be taken. The name on the Home Screen stays MacDeck either way.
   - SKU: anything, such as `macdeck`.

An API key works in place of the Xcode account. Make a team key at App Store Connect > Users and Access > Integrations. It needs Admin access, because signing for distribution does.

## Install it yourself

1. Run `scripts/testflight.sh` and wait for Apple's email saying the build is processed.
2. In App Store Connect, open the app, then **TestFlight**. Click **+** next to **Internal Testing**, name the group, and leave automatic distribution on.
3. Click **Invite Testers**, check your name, and click **Add**. Internal testers must be users in your App Store Connect team. There can be 100, and builds for them don't go through review.
4. On your iPhone or iPad, install TestFlight from the App Store, sign in with the invited account, and accept the invitation.

A build works for 90 days. The version people see is `MARKETING_VERSION` in the Xcode project.

## What to Test

> Pair with your Mac by scanning the code in MacDeck's menu bar panel, with Tailscale on. Then:
>
> - Move, click, drag, scroll and right-click. Try both Trackpad and Touch in Settings.
> - Type with the on-screen keyboard and with a hardware keyboard.
> - Fold and unfold iPhone Duo, rotate, and resize the window on iPad.
> - Switch between Wi-Fi and cellular while connected. It should reconnect by itself.
> - Lock the device for a minute and come back.
>
> Please say which device you used and whether the picture was sharp, smooth and quick to respond.

## Review notes

Only external testing needs review. Fill in the bracketed part first.

> MacDeck is a remote desktop app. It shows and controls the user's own Mac, which runs our free companion app. Nothing is sold in the app, there are no accounts, and we receive no data. The app mirrors the whole Mac and isn't tied to particular software.
>
> To review it, open MacDeck, tap Enter Address Instead, and use this address and code: [address and code of a Mac or demo server you keep running during review].
>
> Plain HTTP: the user's Mac is reached at a private Tailscale address (100.64.0.0/10). Tailscale encrypts that traffic with WireGuard, and the Mac has no public host name to get a certificate for. Connections over HTTPS are used where the user has turned on Tailscale's certificates.
>
> The camera scans the pairing code. The local network is used only if the user pairs over Wi-Fi without Tailscale.

A reviewer can't join your Tailscale network, so the address must be one they can reach over HTTPS. Don't put the demo server on the internet as it is: anyone with the code can run commands on that computer.

If App Store Connect asks about encryption, the app uses only what's built into iOS, and `Info.plist` already says so.
