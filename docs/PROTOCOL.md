# MacDeck protocol, version 2

How clients talk to the Mac app. The source of truth is `WebServer.swift` in `mac-agent/`, and `MacSession.swift` in `apps/ios/`.

The Mac listens on port 9455 for HTTP and WebSocket. Tailscale can also serve that port as HTTPS on 443. Without the local network setting, the Mac drops connections that don't come from loopback, `100.64.0.0/10` or Tailscale's IPv6 range.

## HTTP

Requests need `Authorization: Bearer <token>`, or `?token=` where a header can't be set. Only `/api/health`, `/api/pair` and the web app's files are open. Every response closes the connection. Errors are `{ "error": "..." }`, and 401 means the token is missing or was removed.

| Request | Response |
| --- | --- |
| `GET /api/health` | `ok`, `app` (always `MacDeck`), `version`, `mode`, `protocol` (2), `hostname`, `port`, `requiresPairing`, `tailscaleIP`, `tailscaleDNS`, `tailscaleUrl`, `lanIP`, `lanUrl`. Unknown addresses are empty strings. |
| `POST /api/pair` with `{ pin, deviceName? }` | `{ token, sessionId, deviceName, hostname }`. 401 for a wrong code, 429 after eight in five minutes. |
| `GET /api/state` | The [state](#state) object. |
| `GET /api/reachability` | `{ items: [{ id, level, title, detail }] }`: what could cut the Mac off, worded for people. `level` is `good`, `note` or `warning`. Takes a few seconds, and works while paused. |
| `GET /api/icon?bundle=<id>` or `?path=<app path>` | PNG, or 404. |
| `GET /api/files?path=` | `{ path, parent, home, entries: [{ name, path, isDirectory, size, modifiedAt }], problem? }`. Hidden files are left out. No path means the home folder. `problem` says why a folder couldn't be read. |
| `GET /api/files/download?path=` | The file's bytes. |
| `POST /api/files/upload?dir=&name=` with the bytes | `{ ok, path, size }`. No `dir` means Downloads. A file with the same name is replaced. |
| `POST /api/files/reveal` with `{ path }` | `{ ok }`, and Finder shows the file. |
| `GET /api/lists` | `{ lists? }`, the quick replies and saved commands all devices share: `{ replies: [text], commands: [{ name, command }] }`. Missing until a device saves some. |
| `POST /api/lists` with `{ replies, commands }` | `{ ok }`. Replaces the lists. Both work while paused. |
| `POST /api/terminal/exec` with `{ command, cwd? }` | `{ exitCode, stdout, stderr, cwd }`. Runs in zsh for up to 20 seconds. 423 while paused. |
| `GET /api/push` | `{ ready }`: whether this Mac can send notifications through Apple. |
| `POST /api/push` with `{ device? }` | `{ ok, ready }`. `device` is the iPhone's push token in hex. Without it, notifications stop. |
| `GET /api/dialogs?known=&wait=` | `{ dialogs, alerts }`: the [dialogs](#dialogs) on screen, and the `id`s worth a notification. With `wait` (up to 50 seconds), it answers once `alerts` is no longer `known`, a list with commas. 423 while paused. |
| `POST /api/dialogs/answer` with `{ id, allow }` or `{ id, button }` | `{ ok }` once the dialog is gone. 410 if it isn't on screen anymore, 409 if macOS didn't take the press, 423 while paused. |

A request body can be 64 KB, or 100 MB with a valid token.

**Pairing.** The code is six digits. It changes after each successful pairing and after 20 wrong tries, unless it was fixed with `MACDECK_PIN` or `--pin`. The QR code holds `<address>/?pin=<code>`. A token is 64 hex characters and lasts until the device is removed.

## WebSocket

Connect to `/ws` with the token as a header or `?token=`. These query items are optional:

| Item | Meaning |
| --- | --- |
| `device` | Name shown on the Mac. |
| `cursor=client` | Marks a native client. It draws the pointer itself, gets `cursor`, `cursor.image`, `glow`, `route` and `focus`, and must send something at least every 10 seconds or it is disconnected. |
| `codec`, `fps`, `quality`, `scale` | First stream settings, with the same limits as `stream.config`. |

The iOS app sends `cursor=client&codec=hevc&fps=120&quality=90&scale=2`, or 60 fps with "Extra smooth motion" off.

JSON goes in text frames, with the message type in `t`. Video and sound go in binary frames. Don't split a message over several frames: the Mac doesn't reassemble them. A message can't be larger than 32 MB.

### Video and sound

Each binary message has a 16-byte big-endian header, then the payload.

| Offset | Size | Field |
| --- | --- | --- |
| 0 | 1 | Type: 1 JPEG, 2 H.264, 3 sound, 4 HEVC |
| 1 | 1 | Flags: bit 0 is set on frames that decode on their own. Bit 1 is always set for video and means nothing. |
| 2 | 2 | Display index |
| 4 | 2 | Width in pixels. For sound, 48000, the sample rate. |
| 6 | 2 | Height in pixels. For sound, 2, the channel count. |
| 8 | 4 | Sequence number, which goes up by one for each video frame. Sound repeats the latest one. |
| 12 | 4 | Send time in Unix milliseconds, modulo 2^32 |

- **H.264** is Annex B with four-byte start codes, Main profile, no B-frames. Each keyframe starts with its SPS and PPS.
- **HEVC** is the same, Main profile, with a VPS, SPS and PPS before each keyframe. Its colors are Display P3 with the sRGB curve, and the stream says so.
- **Sound** is 16-bit little-endian stereo PCM.
- The longer side is at most 2560 pixels, or 5120 for HEVC, and never more than the display has. Pictures too large for 120 frames a second are sent at 60. A still screen sends no new frames, apart from up to eight that sharpen the last picture.

There is one stream, so one client's settings apply to all of them. HEVC is used only while every client asked for it. The pointer is left out of the video only when every client draws its own.

### Pacing

1. Send `stream.ack` with `seq` as soon as each video frame arrives.
2. The Mac allows 3 to 16 unacknowledged frames, about one round trip plus two. Past that it skips captures before encoding them, so no H.264 frame is ever missing from the middle.
3. If the oldest frame waits more than 1.5 seconds, that client gets nothing until the next keyframe and stops holding others back.
4. The H.264 bitrate falls when acks show frames queueing and climbs back slowly. It starts at two thirds of the ceiling, which is `quality` × 200 kbit/s, between 3.5 and 20 Mbit/s. The floor is 1.5 Mbit/s.
5. Send `stream.keyframe` if decoding fails.

A client that never acks isn't paced.

### Client to Mac

Unknown messages are ignored. While paused, everything except `ping`, `stream.*` and `clipboard.get` is refused with a `toast`.

| Message | Fields |
| --- | --- |
| `ping` | `ts`, any number. It comes back in `pong`. |
| `stream.ack` | `seq` |
| `stream.keyframe` | |
| `stream.config` | Any of `displayIndex`, `fps` (5 to 120), `quality` (30 to 95), `scale` (0.5 to 2, pixels per point), `codec`, `audio`. `codec: "h264"` gives H.264 and `"hevc"` gives HEVC, or H.264 if the Mac can't encode it. Anything else, `"auto"` included, gives JPEG. |
| `mouse.move` | `dx`, `dy` in points. `confine: true` keeps the pointer on the shown display. |
| `mouse.abs` | `x`, `y` from 0 to 1 on the shown display |
| `mouse.down`, `mouse.up` | `button` (`left`, `right`, `middle`), `x?`, `y?`, and `count?` on `down` |
| `mouse.click` | `button`, `count` (default 1), `x?`, `y?`. `onlyLast: true` sends just the last click of a multi-click whose earlier clicks were already sent. |
| `mouse.scroll` | `dx`, `dy` in pixels |
| `gesture` | `name`: `mission_control`, `app_expose`, `space_left`, `space_right`, `launchpad`, `show_desktop`, `zoom_in`, `zoom_out`, `smart_zoom` |
| `key.down`, `key.up`, `key.tap` | `code`, `modifiers?` from `cmd`, `opt`, `ctrl`, `shift`, `fn`. Codes are the browser's `KeyboardEvent.code` names, such as `KeyA`. |
| `key.text` | `text`, any Unicode |
| `shortcut` | `name`: see `triggerShortcut` in `InputController.swift` |
| `sys.volume`, `sys.brightness` | `value`, a whole number from 0 to 100 |
| `sys.mute` | `muted` |
| `sys.media` | `action`: `play_pause`, `next`, `prev`, `stop` |
| `sys.power` | `action`: `lock`, `sleep_display`, `sleep`, `restart`, `shutdown`. The last two need `confirm: true`. |
| `sys.toggle` | `name`: `dark_mode` or `caffeinate`. `value?` sets it instead of toggling. |
| `sys.display` | `index` of the display to show |
| `sys.update` | Updates and restarts the Mac app |
| `app.activate`, `app.hide`, `app.quit` | `bundleId` |
| `app.launch` | `nameOrPath` |
| `window.tile` | `layout`: `left`, `right`, `top`, `bottom`, `maximize`, `center`, `minimize`, `close`, `fullscreen` |
| `clipboard.get` | |
| `clipboard.set` | `text`, `paste?` |
| `assistant.start` | `text`, `place?` (an `id` from `places`). Ignored while a task is running. |
| `assistant.guide` | `text`, advice for the running task |
| `assistant.pause`, `assistant.resume`, `assistant.stop`, `assistant.clear` | `stop` works while MacDeck is paused. `clear` forgets a task that is over or lost. |
| `assistant.answer` | `id` of the `ask`, `text` |
| `assistant.decide` | `id` of the `ask`, `allow`. `always: true` also allows the same `kind` of action for the rest of the task. |
| `dialog.answer` | `id` of a [dialog](#dialogs), and `button`, the `id` of one of its buttons, or `allow` for a plain question. A failure comes back as a `toast`. |
| `files.list`, `files.reveal`, `terminal.exec` | The same fields as over HTTP, plus `reqId`. The answer is `rpc.res`. |

Any `mouse.move` or `mouse.abs` can carry `n`, a number that goes up. The Mac answers with the pointer's new place and the same `n`, so the client can correct its own guess. `mouse.click` does this too when it has `x`.

When a client disconnects, the Mac releases any keys and buttons still held.

### Mac to client

| Message | Fields |
| --- | --- |
| `state` | `data`, the [state](#state) object. Sent on connect, on changes, and every 3 seconds. |
| `pong` | `ts` from the `ping`, `hostTs` in Unix milliseconds |
| `clipboard` | `text`, `updatedAt` |
| `toast` | `level` (`info`, `success`, `warn`), `message` |
| `rpc.res` | `reqId`, `ok`, `data` |
| `cursor` | `x`, `y` from 0 to 1, and `n`, the last pointer number received |
| `cursor.image` | `png` in base64, size `w`, `h` and hot spot `hx`, `hy`, all in points |
| `glow` | `c`, eight `0xRRGGBB` numbers: the screen's average colors, four across the top half then four across the bottom. At most five times a second. |
| `route` | `direct`, and `relay`, the Tailscale relay's name. Sent three times in the first half minute, then about every five minutes. |
| `assistant` | `data`, the [Ask Your Mac](#ask-your-mac) status. Sent to native clients on connect and on changes. |
| `dialogs` | `data`, the list of [dialogs](#dialogs). Sent to native clients on connect and on changes, and empty while paused. |
| `leaving` | None. The Mac is about to restart, shut down or log out. Someone can still cancel that. |
| `focus` | `text`: whether the last left click landed in a text field |

### State

`app`, `version`, `mode`, `hostname`, `osVersion`, `paused`, `activeDisplayIndex`, `displays`, `volume`, `muted`, `brightness`, `darkMode`, `caffeinate`, `battery`, `telemetry`, `activeApp`, `runningApps`, `installedApps`, `clipboardPreview`, `network`, `permissions`, `stream`. `Models.swift` in `mac-agent/` has the type of each.

A display's `width` and `height` are in pixels. Divide by its `scale` for the points `mouse.move` uses.

### Dialogs

The questions macOS itself is asking on the Mac's screen, such as whether an app may read a folder. See [ALERTS.md](ALERTS.md).

| Field | Meaning |
| --- | --- |
| `id` | Names this one appearance of the dialog. Asked again, the same question has a new `id`. |
| `title`, `detail` | The question, and the rest of the text |
| `buttons` | `id` and `title` of each, in macOS's own words |
| `canAnswer` | False for passwords and Touch ID, which need someone at the screen |
| `allow`, `deny` | The buttons that mean yes and no. Missing unless it is a plain question with just those two. |

Before it presses anything, the Mac checks that the dialog still says what the device was shown.

### Ask Your Mac

`places` lists the desktops NOCA is set up for: `id`, `name`, `isThisMac`. It is empty until [NOCA is set up](ASK_YOUR_MAC.md). `task` is missing when there is none:

| Field | Meaning |
| --- | --- |
| `id`, `request`, `place` | What was asked, and where it runs |
| `state` | `starting`, `working`, `asking`, `pausing`, `paused`, `done`, `failed` or `stopped` |
| `steps` | `id`, `title`, and `state`: `waiting`, `working`, `done` or `failed` |
| `doing` | What is happening right now, in a few words |
| `ask` | `id`, `question`, `actions`. With actions it asks for permission, and each has a `title`, the full `detail`, and a `kind` (`pointer`, `browser`) if it can be allowed for the whole task. |
| `answer`, `unmet` | The outcome, and what wasn't done or confirmed |
| `problem`, `isLost` | What went wrong, and whether NOCA has stopped answering |

`mouse.*`, `key.*`, `gesture` and `shortcut` messages pause a task that is working on this Mac.

## The demo server

`demo-server/server.mjs` speaks the same protocol, with these differences: video is always JPEG and isn't paced, there is no sound, the pairing code never changes, tokens last until it stops, icons are always 404, and `/api/health` has no `tailscaleIP`, `tailscaleDNS` or `lanIP`. `assistant.start` acts out a pretend task that changes nothing.
