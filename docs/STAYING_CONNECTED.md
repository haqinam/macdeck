# Staying connected

How MacDeck stays in reach while you're away, and what it can't do by itself. **Settings → Staying Connected** in the phone apps shows how your own Mac is set up.

| What happens | What MacDeck does |
| --- | --- |
| The connection drops | The phone keeps trying until the Mac answers. You don't pair again. |
| MacDeck crashes | It reopens within about 45 seconds. |
| MacDeck freezes | It is closed and reopened after about three minutes of silence, unless the whole Mac is overloaded. |
| The Mac restarts | MacDeck opens once someone logs in on the Mac. |
| The Mac is idle | It stays awake while it's plugged in and the lid is open. |

Reopening goes with **Open at login** in MacDeck's settings. If you click **Quit**, MacDeck stays closed.

## Why a restart needs you at the Mac

With FileVault on, a Mac that restarts waits for a password before it starts macOS. The usual Tailscale apps for the Mac don't run before login, and neither can MacDeck. So no app on the Mac can bring the connection back at that point.

You can make it less likely:

- In System Settings → General → Software Update → Automatic Updates, turn off installing macOS updates.
- In Tailscale's [admin console](https://login.tailscale.com/admin/machines), turn off key expiry for the Mac, or sign in again before it expires.
- Leave the Mac plugged in with the lid open.

Turning FileVault off and logging in automatically also works, but then anyone who takes the Mac can read everything on it.

## A second way in

On Apple silicon with macOS 26 or later, you can [enter the FileVault password over SSH](https://support.apple.com/guide/security/sec8447f5049) after a restart. The Mac isn't on Tailscale yet, so another device at home that is always on has to pass you through.

1. On that device, set up Tailscale as a [subnet router](https://tailscale.com/kb/1019/subnets) for your home network.
2. On the Mac, turn on **Remote Login** and **Screen Sharing** in System Settings → General → Sharing, for your account only. Use a strong password.
3. Give the Mac a fixed address in your router's settings. Use Ethernet if you can: waiting for the password, some Macs don't join Wi-Fi.

After a restart:

1. With an SSH app on your phone, connect to the Mac's home address and enter your Mac password. The connection closes while macOS starts.
2. With a screen sharing (VNC) app, connect to the same address and log in. Tailscale and MacDeck open, and the phone app reconnects.

**Try it once while you're next to the Mac.** Restart it and go through both steps before you rely on them.
