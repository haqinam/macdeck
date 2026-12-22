# MacDeck Wire Protocol v1

Both the native Swift macOS host agent (`mac-agent/`) and the development simulator (`demo-server/`) implement this exact protocol so the PWA client (`web-client/`) works identically against both.

## Transport

- **HTTP(S)**: Serves static PWA files from `web-client/` on port `9455` (proxied over HTTPS via `tailscale serve` on port `443`).
- **REST API** (requires `Authorization: Bearer <token>` header except `/api/health` and `/api/pair`):
  - `GET /api/health` -> `{ ok, app, version, mode, hostname, tailscaleUrl, lanUrl, displays, requiresPairing }`
  - `POST /api/pair` `{ pin, deviceName }` -> `{ token, sessionId, macInfo }`
  - `GET /api/state` -> full system state snapshot (displays, volume, brightness, darkMode, caffeinate, battery, runningApps, installedApps, activeApp, clipboardPreview, tailscale, quality)
  - `GET /api/files?path=<relativeOrAbs>` -> directory listing
  - `GET /api/files/download?path=<path>` -> binary file download
  - `POST /api/files/upload?dir=<dir>&name=<filename>` -> raw file body upload to Mac (`~/Downloads` default)
  - `POST /api/files/reveal` `{ path }` -> reveal file in Finder
  - `POST /api/terminal/exec` `{ command, cwd? }` -> `{ exitCode, stdout, stderr, cwd }`
- **WebSocket**: `ws(s)://<host>/ws?token=<token>&device=<name>`
  - Supports **text JSON frames** for control & state synchronization and **binary frames** for low-latency video & audio streams.

## Binary Frame Header (16 bytes, big-endian)

| Offset | Size | Field | Description |
|--------|------|-------|-------------|
| 0 | 1 | `type` | `0x01` = JPEG frame, `0x02` = H.264 Annex-B video packet, `0x03` = PCM Int16 Stereo 48kHz audio packet |
| 1 | 1 | `flags` | Bit 0: keyframe (H.264), Bit 1: cursor included |
| 2 | 2 | `displayId` | Active display index (uint16) |
| 4 | 2 | `width` | Frame width in pixels (uint16) |
| 6 | 2 | `height` | Frame height in pixels (uint16) |
| 8 | 4 | `seq` | Monotonic frame sequence number (uint32) |
| 12 | 4 | `timestampMs` | Capture timestamp in ms mod 2^32 (uint32) |
| 16+ | N | `payload` | Encoded video/audio bytes |

## JSON Control Messages (Client -> Host)

- **Stream config & flow control**:
  - `{ t: "stream.config", displayIndex, fps, quality, scale, codec: "auto"|"h264"|"jpeg", audio: bool }`
  - `{ t: "stream.ack", seq, clientTs }` (used for RTT + adaptive backpressure)
  - `{ t: "ping", ts }` -> Host replies `{ t: "pong", ts, hostTs }`
- **Pointer & Trackpad**:
  - `{ t: "mouse.move", dx, dy }` (relative trackpad delta in logical points)
  - `{ t: "mouse.abs", x, y }` (normalized `0.0..1.0` coordinates on active display)
  - `{ t: "mouse.down", button: "left"|"right"|"middle", x?, y? }`
  - `{ t: "mouse.up", button: "left"|"right"|"middle", x?, y? }`
  - `{ t: "mouse.click", button: "left"|"right"|"middle", count: 1|2|3, x?, y? }`
  - `{ t: "mouse.scroll", dx, dy, phase?: "began"|"changed"|"ended" }`
  - `{ t: "gesture", name: "mission_control"|"app_expose"|"space_left"|"space_right"|"launchpad"|"show_desktop"|"zoom_in"|"zoom_out"|"smart_zoom" }`
- **Keyboard**:
  - `{ t: "key.down", code, key?, modifiers?: ["cmd","opt","ctrl","shift","fn"] }`
  - `{ t: "key.up", code, key?, modifiers?: [...] }`
  - `{ t: "key.tap", code, key?, modifiers?: [...] }`
  - `{ t: "key.text", text }` (full Unicode / dictation / native mobile keyboard string)
  - `{ t: "shortcut", name }` (named macOS shortcuts like `spotlight`, `app_switcher`, `force_quit`, `screenshot`, `lock_screen`, `emoji`, `copy`, `paste`, `cut`, `undo`, `redo`, `save`, `find`, `select_all`, `new_tab`, `close_window`, `quit_app`, `refresh`)
- **System Controls**:
  - `{ t: "sys.volume", value: 0..100 }` / `{ t: "sys.mute", muted: bool }`
  - `{ t: "sys.brightness", value: 0..100 }`
  - `{ t: "sys.media", action: "play_pause"|"next"|"prev"|"stop" }`
  - `{ t: "sys.power", action: "lock"|"sleep_display"|"sleep"|"restart"|"shutdown", confirm?: true }`
  - `{ t: "sys.toggle", name: "dark_mode"|"caffeinate"|"dnd", value?: bool }`
  - `{ t: "sys.display", index: number }`
- **Apps & Window Management**:
  - `{ t: "app.activate", bundleId }`
  - `{ t: "app.quit", bundleId }`
  - `{ t: "app.hide", bundleId }`
  - `{ t: "app.launch", nameOrPath }`
  - `{ t: "window.tile", layout: "left"|"right"|"top"|"bottom"|"maximize"|"center"|"minimize"|"close"|"fullscreen" }`
- **Clipboard**:
  - `{ t: "clipboard.get" }`
  - `{ t: "clipboard.set", text, paste?: bool }`

## JSON Messages (Host -> Client)

- `{ t: "state", data: { ... } }` (pushed on connect & whenever system state changes)
- `{ t: "clipboard", text, updatedAt }`
- `{ t: "pong", ts, hostTs }`
- `{ t: "toast", level: "info"|"success"|"warn"|"error", message }`
- `{ t: "error", message }`
