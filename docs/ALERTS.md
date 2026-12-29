# Questions from your Mac

An app or an agent working on your Mac can get stuck on a macOS permission dialog that nobody sees. MacDeck notices the dialog, tells your phone, and presses the button you choose.

MacDeck never answers by itself. An answer names one dialog, and is used only while that same dialog is still on the screen.

## What can be answered

| Dialog | From the notification | In MacDeck |
| --- | --- | --- |
| Allow or Don't Allow: files and folders, controlling other apps, microphone, camera, contacts, local network, firewall | Yes | Yes |
| More than two choices, or a Mac that isn't in English | Opens MacDeck | Yes, with the Mac's own buttons |
| Accessibility and the first Screen Recording request, which only lead to System Settings | Opens MacDeck | Finish in System Settings on the Mac's screen |
| Passwords and Touch ID | Opens MacDeck | On the Mac's screen, by typing the password. Touch ID needs you at the Mac. |

The notification is sent after a second or two if nobody has touched the Mac for a minute, and otherwise after ten seconds. It disappears once the dialog is answered anywhere.

**Allow** needs Face ID, Touch ID or the passcode, or an unlocked Apple Watch on your wrist. **Don't Allow** never does.

## How it gets there

- **iPhone and iPad:** through Apple's notification service, because iOS lets nothing else wake a closed app. The Mac sends the dialog's title and the Mac's name to Apple. The answer goes straight to your Mac over Tailscale, so Tailscale has to be on.
- **Apple Watch:** iOS passes the notification on while the iPhone is locked and the Watch is on your wrist. The buttons work there, and nothing has to be installed. The answer still goes through the iPhone.
- **Android:** MacDeck holds a quiet request open to the Mac over Tailscale, and shows a small standing notification while it does. Nothing goes through Google.

## Setting up the Mac for iPhone

Apple accepts notifications only with a push key from the developer account that signed the iPhone app.

1. In [Apple's developer account](https://developer.apple.com/account/resources/authkeys/list), create a key with **Apple Push Notifications service**, for the topic `com.roamresilient.macdeck` and both environments. It can be downloaded once.
2. Run `scripts/set-up-alerts.sh <AuthKey file> <key ID>` on the Mac, then reopen MacDeck.

**Never put this key in the repository or in an app that other people get.** It can send notifications to everyone who has MacDeck. Before MacDeck for Mac is given to others, sending has to move to a small server that holds the key.
