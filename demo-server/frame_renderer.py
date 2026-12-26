#!/usr/bin/env python3
"""Persistent Pillow macOS desktop frame renderer for MacDeck simulator.

Reads one JSON state line per request from stdin and writes:
  4-byte big-endian JPEG byte length + raw JPEG bytes
to stdout.
"""
import io
import json
import struct
import sys
from PIL import Image, ImageDraw, ImageFont

W, H = 1280, 800


def load_font(size: int, mono: bool = False):
    candidates = (
        [
            "/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf",
            "/usr/share/fonts/truetype/liberation/LiberationMono-Regular.ttf",
        ]
        if mono
        else [
            "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
            "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
            "/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf",
        ]
    )
    for path in candidates:
        try:
            return ImageFont.truetype(path, size)
        except Exception:
            pass
    return ImageFont.load_default()


FONT_SM = load_font(14)
FONT_MD = load_font(17)
FONT_LG = load_font(22)
FONT_MONO = load_font(15, mono=True)


def draw_wallpaper(img: Image.Image, dark: bool, display_idx: int):
    draw = ImageDraw.Draw(img)
    if dark:
        top = (14, 24, 42) if display_idx == 0 else (20, 32, 38)
        bot = (8, 12, 22) if display_idx == 0 else (10, 16, 24)
    else:
        top = (42, 108, 186) if display_idx == 0 else (48, 134, 158)
        bot = (182, 214, 242) if display_idx == 0 else (196, 224, 232)

    for y in range(0, H, 4):
        t = y / H
        c = tuple(int(top[i] * (1 - t) + bot[i] * t) for i in range(3))
        draw.rectangle([0, y, W, y + 4], fill=c)

    # Subtle curved ridge accents (inspired by macOS Ventura/Sonoma abstract waves)
    wave_c1 = (24, 48, 86) if dark else (86, 152, 220)
    wave_c2 = (18, 66, 98) if dark else (126, 182, 234)
    draw.ellipse([-140, 260, 920, 1080], fill=wave_c1)
    draw.ellipse([420, 340, 1480, 1140], fill=wave_c2)


def render_frame(st: dict) -> bytes:
    dark = bool(st.get("darkMode", True))
    display_idx = int(st.get("activeDisplayIndex", 0))
    quality = max(35, min(92, int(st.get("quality", 72))))
    scale = max(0.45, min(1.0, float(st.get("scale", 0.85))))

    img = Image.new("RGB", (W, H), (12, 16, 24))
    draw_wallpaper(img, dark, display_idx)
    draw = ImageDraw.Draw(img)

    # macOS Menu Bar
    bar_bg = (22, 26, 34) if dark else (238, 242, 247)
    bar_fg = (236, 240, 246) if dark else (22, 26, 34)
    draw.rectangle([0, 0, W, 32], fill=bar_bg)
    active_app = st.get("activeApp", "Notes")
    draw.text((16, 7), f"   {active_app}    File   Edit   View   Window   Help", fill=bar_fg, font=FONT_SM)

    batt = st.get("battery", {})
    vol = st.get("volume", 65)
    muted = st.get("muted", False)
    status_right = f"Vol {'Mute' if muted else f'{vol}%'}   |   {batt.get('percent', 92)}%   |   Tailscale   |   {st.get('clock', '09:45')}"
    draw.text((W - 410, 7), status_right, fill=bar_fg, font=FONT_SM)

    # Active Window (respecting window tiling rectangle!)
    win = st.get("window", {"x": 140, "y": 82, "w": 960, "h": 570})
    wx, wy, ww, wh = int(win["x"]), int(win["y"]), int(win["w"]), int(win["h"])
    win_bg = (24, 27, 33) if dark else (248, 249, 252)
    title_bg = (34, 38, 46) if dark else (232, 235, 240)
    win_fg = (232, 237, 245) if dark else (26, 30, 38)
    muted_fg = (138, 148, 166) if dark else (98, 108, 124)

    if not st.get("missionControl", False):
        # Shadow + rounded window frame
        draw.rounded_rectangle([wx + 6, wy + 8, wx + ww + 6, wy + wh + 8], radius=14, fill=(4, 6, 10))
        draw.rounded_rectangle([wx, wy, wx + ww, wy + wh], radius=14, fill=win_bg, outline=(72, 80, 96), width=1)
        draw.rounded_rectangle([wx, wy, wx + ww, wy + 38], radius=14, fill=title_bg)
        draw.rectangle([wx, wy + 24, wx + ww, wy + 38], fill=title_bg)

        # Traffic lights
        draw.ellipse([wx + 16, wy + 13, wx + 28, wy + 25], fill=(255, 95, 87))
        draw.ellipse([wx + 36, wy + 13, wx + 48, wy + 25], fill=(254, 188, 46))
        draw.ellipse([wx + 56, wy + 13, wx + 68, wy + 25], fill=(40, 200, 64))
        draw.text((wx + 90, wy + 10), f"{active_app} — MacDeck Live Session (Display {display_idx + 1})", fill=win_fg, font=FONT_SM)

        # Window content: live editable scratchpad + recent event log
        max_chars = max(24, (ww - 48) // 9)
        raw_lines = st.get("typedBuffer", "").splitlines()
        typed_lines = []
        for rl in raw_lines:
            if not rl:
                typed_lines.append("")
            else:
                for i in range(0, len(rl), max_chars):
                    typed_lines.append(rl[i:i + max_chars])
        typed_lines = typed_lines[-10:]
        draw.text((wx + 24, wy + 56), f"Space #{st.get('spaceIndex', 1)} · Touch, Trackpad & Keyboard"[:max_chars], fill=(86, 166, 255), font=FONT_MD)
        draw.line([wx + 24, wy + 88, wx + ww - 24, wy + 88], fill=(56, 64, 78), width=1)

        y_cursor = wy + 104
        if not typed_lines:
            draw.text((wx + 24, y_cursor), "Type on Mac keyboard or tap display…", fill=muted_fg, font=FONT_MONO)
        else:
            for line in typed_lines:
                draw.text((wx + 24, y_cursor), line, fill=win_fg, font=FONT_MONO)
                y_cursor += 24

        # Live event feed footer inside window
        events = st.get("recentEvents", [])[-5:]
        ev_y = wy + wh - 134
        draw.line([wx + 24, ev_y - 10, wx + ww - 24, ev_y - 10], fill=(56, 64, 78), width=1)
        draw.text((wx + 24, ev_y), "LIVE INPUT TELEMETRY", fill=muted_fg, font=FONT_SM)
        ev_y += 22
        for ev in events:
            draw.text((wx + 24, ev_y), f"› {ev[:max_chars - 2]}", fill=(112, 224, 152) if dark else (24, 128, 68), font=FONT_MONO)
            ev_y += 20
    else:
        # Mission Control overview
        draw.text((40, 56), "Mission Control — Spaces 1 · 2 · 3", fill=(240, 244, 250), font=FONT_LG)
        cards = [("Notes", 80, 140), ("Safari", 460, 140), ("Terminal", 840, 140)]
        for title, cx, cy in cards:
            draw.rounded_rectangle([cx, cy, cx + 340, cy + 230], radius=14, fill=win_bg, outline=(96, 165, 250), width=2)
            draw.text((cx + 20, cy + 18), title, fill=win_fg, font=FONT_MD)
            draw.text((cx + 20, cy + 56), "Click to focus window", fill=muted_fg, font=FONT_SM)

    # Spotlight overlay
    if st.get("spotlight", False):
        sx, sy, sw, sh = 340, 180, 600, 68
        draw.rounded_rectangle([sx, sy, sx + sw, sy + sh], radius=16, fill=(32, 36, 44), outline=(96, 165, 250), width=2)
        draw.text((sx + 24, sy + 20), f"Spotlight Search: {st.get('spotlightQuery', 'Type to search Mac…')}", fill=(240, 245, 252), font=FONT_LG)

    # HUD Overlay (Volume / Brightness / Media)
    hud = st.get("hud")
    if hud:
        hx, hy, hw, hh = 510, 560, 260, 74
        draw.rounded_rectangle([hx, hy, hx + hw, hy + hh], radius=16, fill=(20, 24, 30), outline=(88, 98, 114), width=1)
        draw.text((hx + 20, hy + 14), hud.get("label", ""), fill=(240, 244, 250), font=FONT_MD)
        if "percent" in hud and hud["percent"] is not None:
            pct = max(0, min(100, int(hud["percent"])))
            draw.rounded_rectangle([hx + 20, hy + 46, hx + hw - 20, hy + 56], radius=5, fill=(52, 58, 70))
            fill_w = int((hw - 40) * (pct / 100.0))
            if fill_w > 0:
                draw.rounded_rectangle([hx + 20, hy + 46, hx + 20 + fill_w, hy + 56], radius=5, fill=(59, 130, 246))

    # macOS Dock
    dock_w = 540
    dock_x = (W - dock_w) // 2
    draw.rounded_rectangle([dock_x, H - 74, dock_x + dock_w, H - 14], radius=18, fill=(28, 33, 42) if dark else (228, 234, 242), outline=(80, 90, 108), width=1)
    dock_apps = [
        ("Fn", (59, 130, 246)),
        ("Sf", (14, 165, 233)),
        ("Nt", (245, 158, 11)),
        ("Tm", (34, 197, 94)),
        ("Vs", (37, 99, 235)),
        ("Ms", (239, 68, 68)),
        ("St", (100, 116, 139)),
    ]
    for i, (abbr, col) in enumerate(dock_apps):
        ix = dock_x + 22 + i * 72
        iy = H - 64
        draw.rounded_rectangle([ix, iy, ix + 44, iy + 44], radius=11, fill=col)
        draw.text((ix + 11, iy + 13), abbr, fill=(255, 255, 255), font=FONT_MD)

    # macOS Cursor Arrow
    cx = int(max(0, min(W - 1, st.get("cursorX", W // 2))))
    cy = int(max(0, min(H - 1, st.get("cursorY", H // 2))))
    arrow = [(cx, cy), (cx, cy + 24), (cx + 6, cy + 18), (cx + 12, cy + 28), (cx + 16, cy + 26), (cx + 10, cy + 16), (cx + 18, cy + 16)]
    if st.get("showsCursor", True):
        draw.polygon(arrow, fill=(255, 255, 255), outline=(10, 12, 16))

    # Brightness dimming simulation
    brightness = max(15, min(100, int(st.get("brightness", 80))))
    if brightness < 100:
        factor = 0.45 + 0.55 * (brightness / 100.0)
        img = img.point(lambda p: int(p * factor))

    if scale < 0.99:
        tw = max(320, int(W * scale) & ~1)
        th = max(200, int(H * scale) & ~1)
        img = img.resize((tw, th), Image.Resampling.BILINEAR)

    buf = io.BytesIO()
    img.save(buf, format="JPEG", quality=quality, optimize=False)
    return buf.getvalue()


def main():
    out = sys.stdout.buffer
    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        try:
            state = json.loads(line)
            jpeg = render_frame(state)
            out.write(struct.pack(">I", len(jpeg)))
            out.write(jpeg)
            out.flush()
        except Exception:
            out.write(struct.pack(">I", 0))
            out.flush()


if __name__ == "__main__":
    main()
