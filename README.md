# MacDeck — Complete Remote Control for macOS

Control your Mac from anywhere as if you were sitting right in front of it—purpose-built for **iPhone / iPhone Duo** and **Samsung Galaxy Z Fold 7** over **Tailscale** and local Wi-Fi.

## What's Included

- **`mac-agent/` — Native Swift macOS Menu Bar Host (macOS 13+, zero external dependencies)**
  - **ScreenCaptureKit** display + system audio streaming (multi-monitor aware)
  - **Hardware VideoToolbox H.264** (WebCodecs) + **GPU Adaptive JPEG** with frame-ACK backpressure so latency never builds up
  - **CoreGraphics (`CGEvent`)** full cursor, multi-touch trackpad, virtual keycodes, Unicode/dictation typing, macOS shortcuts, and media keys
  - **System Controls**: Volume, Mute, Display Brightness, Media Play/Pause/Next/Prev, Dark Mode, Keep Awake (`caffeinate`), Lock/Sleep/Restart/Shut Down
  - **Window Manager (`AXUIElement`)**: Left/Right/Top/Bottom Half, Fill, Center, Fullscreen, Minimize, Close
  - **App Switcher & Launcher**, **Two-Way Clipboard Sync**, **File Browser / Upload / Download / Reveal in Finder**, and **Remote zsh Terminal**
  - **Tailscale Auto-Discovery**: Detects your Tailscale IP & MagicDNS URL, includes 1-click `tailscale serve` HTTPS setup, 6-digit PIN + 256-bit bearer token auth, scannable QR code, and an instant Pause kill-switch in the menu bar
- **`web-client/` — Foldable-First Installable PWA**
  - **Flex / Laptop Mode**: Top half = unobstructed live Mac display, crease = persistent `⌘ ⌥ ⌃ ⇧ fn Esc` + shortcuts Touch Bar, bottom half = Giant Magic Trackpad, full Apple Mac Keyboard, System Deck, Apps, Files, and Terminal (supports CSS `vertical-viewport-segments: 2` and `navigator.devicePosture`!)
  - **Fold Studio Mode**: Side-by-side unfolded Galaxy Z Fold 7 workspace
  - **Full Screen Mode**: Edge-to-edge live Mac display with pinch-to-zoom, direct tap-to-click, long-press right-click, and slide-up control drawer
  - **Magic Trackpad Mode**: Full-screen precision trackpad + Touch Bar for controlling your Mac across the room
- **`demo-server/` — Zero-Dependency Interactive Simulator & Protocol Test Suite**
  - Implements the exact same Wire Protocol v1 so you can preview, test, and customize the PWA without macOS attached

## Quick Start on Your Mac (with Tailscale)

1. Copy the `macdeck/` folder to your Mac.
2. Run the one-command native build & installer:
   ```bash
   chmod +x scripts/install-mac.sh scripts/setup-tailscale.sh
   ./scripts/install-mac.sh
   ```
   This compiles `MacDeckAgent` natively with Swift, builds `~/Applications/MacDeck.app`, enables private Tailscale HTTPS (`tailscale serve --bg --https=443 http://127.0.0.1:9455`), and launches MacDeck in your menu bar.
3. Click the **MacDeck** icon in your Mac's menu bar:
   - Grant **Screen Recording** and **Accessibility** permissions (one-click buttons open the exact System Settings panes).
   - Scan the **QR code** from your **iPhone** or **Galaxy Z Fold 7** (make sure Tailscale is turned on on your phone!).
4. Install as a full-screen app (PWA):
   - **iPhone (Safari)**: Tap **Share → Add to Home Screen**.
   - **Galaxy Z Fold 7 (Chrome / Samsung Internet)**: Tap **Menu → Install app / Add to Home screen**.

> **Tailscale MagicDNS Tip**: Enable **MagicDNS** and **HTTPS Certificates** in your [Tailscale Admin Console → DNS](https://login.tailscale.com/admin/dns) so `tailscale serve` gives your Mac a private valid `https://<mac-name>.<tailnet>.ts.net` certificate (private to your Tailnet only—never exposed to the public internet).

## Run the Interactive Simulator & Tests (Any OS)

```bash
# Run end-to-end wire protocol & control tests
node demo-server/test.mjs

# Start the live interactive Mac simulator on http://127.0.0.1:9455
node demo-server/server.mjs
```
