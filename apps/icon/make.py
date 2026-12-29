#!/usr/bin/env python3
"""Draws the MacDeck icon for every platform from one description.

Run from this folder: python3 make.py
Needs Google Chrome or Chromium (set CHROME to its path) and Pillow.
"""
import json, os, pathlib, shutil, subprocess, tempfile
from PIL import Image

HERE = pathlib.Path(__file__).parent
APPS = HERE.parent
CHROME = os.environ.get("CHROME") or shutil.which("google-chrome") or shutil.which("chromium")

DEFS = """
<linearGradient id="screen" x1="0" y1="0" x2="1" y2="1">
  <stop offset="0" stop-color="#5B7CFF"/><stop offset=".36" stop-color="#A66BFF"/>
  <stop offset=".68" stop-color="#FF6F9C"/><stop offset="1" stop-color="#FFB25E"/>
</linearGradient>
<linearGradient id="spill" x1="0" y1="0" x2="1" y2="0">
  <stop offset="0" stop-color="#6F7BFF"/><stop offset=".4" stop-color="#C27BFF"/>
  <stop offset=".72" stop-color="#FF7FA0"/><stop offset="1" stop-color="#FFBE73"/>
</linearGradient>
<linearGradient id="fade" x1="0" y1="0" x2="0" y2="1">
  <stop offset="0" stop-color="#fff" stop-opacity=".95"/><stop offset=".5" stop-color="#fff" stop-opacity=".36"/>
  <stop offset="1" stop-color="#fff" stop-opacity=".1"/>
</linearGradient>
<linearGradient id="sheen" x1="0" y1="0" x2=".7" y2="1">
  <stop offset="0" stop-color="#fff" stop-opacity=".5"/><stop offset=".45" stop-color="#fff" stop-opacity="0"/>
</linearGradient>
<linearGradient id="rim" x1="0" y1="0" x2="0" y2="1">
  <stop offset="0" stop-color="#fff" stop-opacity=".9"/><stop offset="1" stop-color="#fff" stop-opacity=".15"/>
</linearGradient>
<radialGradient id="room" cx=".5" cy=".56" r=".62">
  <stop offset="0" stop-color="#34284F"/><stop offset=".5" stop-color="#151320"/><stop offset="1" stop-color="#08080C"/>
</radialGradient>
<mask id="falloff" maskUnits="userSpaceOnUse" x="0" y="0" width="1024" height="1024"><rect y="560" width="1024" height="330" fill="url(#fade)"/></mask>
<filter id="soft" x="-50%" y="-200%" width="200%" height="500%"><feGaussianBlur stdDeviation="22"/></filter>
"""
# The lid leans back, so its top edge is the narrower one. The base comes toward you.
LID = "M262 226 Q264 190 300 190 H724 Q760 190 762 226 L786 548 H238 Z"
BASE = "M238 576 H786 L862 778 Q876 826 826 826 H198 Q148 826 162 778 Z"
PAD = "M400 668 H624 L640 762 Q642 778 626 778 H398 Q382 778 384 762 Z"

lid = f'<path d="{LID}" fill="url(#screen)"/>'
ARROW = "M452 280 V446 L491 410 L517 470 L546 457 L520 399 L573 395 Z"
pointer = f'<path d="{ARROW}" fill="#fff" stroke="#fff" stroke-width="14" stroke-linejoin="round"/>'
lid_glass = f'<path d="{LID}" fill="url(#sheen)"/><path d="{LID}" fill="none" stroke="url(#rim)" stroke-width="5"/>'
base = f'<g mask="url(#falloff)"><path d="{BASE}" fill="url(#spill)"/></g>'
base_glass = f'<path d="{BASE}" fill="none" stroke="#fff" stroke-opacity=".3" stroke-width="4"/><path d="{PAD}" fill="#fff" fill-opacity=".16" stroke="#fff" stroke-opacity=".34" stroke-width="3"/>'
light = '<rect x="226" y="550" width="572" height="24" rx="12" fill="#fff"/>'
glow = '<rect x="226" y="546" width="572" height="34" rx="17" fill="#fff" filter="url(#soft)" opacity=".9"/>'
art = f'<g transform="translate(-61 -52) scale(1.12)">{base + base_glass + glow + lid + lid_glass + pointer + light}</g>'

def svg(body, size=1024):
    return f'<svg xmlns="http://www.w3.org/2000/svg" width="{size}" height="{size}" viewBox="0 0 1024 1024"><defs>{DEFS}</defs>{body}</svg>'

def render(body, size):
    with tempfile.TemporaryDirectory() as folder:
        page, out = pathlib.Path(folder, "icon.html"), pathlib.Path(folder, "icon.png")
        page.write_text(f"<style>*{{margin:0}}svg{{display:block}}</style>{svg(body, size)}")
        subprocess.run([CHROME, "--headless", "--no-sandbox", "--disable-gpu", "--default-background-color=00000000",
                        f"--window-size={size},{size}", f"--screenshot={out}", page.as_uri()], check=True, capture_output=True)
        return Image.open(out).convert("RGBA").copy()

room = '<rect width="1024" height="1024" fill="url(#room)"/>'
full = render(room + art, 1024)

# iPhone and iPad: Icon Composer layers, so the system renders them as real glass.
composer = APPS / "ios/MacDeck/AppIcon.icon"
(composer / "Assets").mkdir(parents=True, exist_ok=True)
for name, body in {"lid": lid, "base": base + base_glass, "light": light + pointer}.items():
    (composer / "Assets" / f"{name}.svg").write_text(svg(f'<g transform="translate(-61 -52) scale(1.12)">{body}</g>'))
def group(name, translucency, shadow):
    return {"layers": [{"image-name": f"{name}.svg", "name": name}], "specular": True,
            "shadow": {"kind": "layer-color" if shadow > .5 else "neutral", "opacity": shadow},
            "translucency": {"enabled": translucency > 0, "value": translucency}}
(composer / "icon.json").write_text(json.dumps({
    "fill": {"linear-gradient": ["display-p3:0.17000,0.13000,0.27000,1.00000", "display-p3:0.03000,0.03000,0.05000,1.00000"]},
    "groups": [group("light", 0, .8), group("lid", .25, .7), group("base", .5, .4)],
    "supported-platforms": {"circles": ["watchOS"], "squares": "shared"},
}, indent=2) + "\n")

# Mac: the standard rounded tile with its margin.
tile = f'<defs><clipPath id="tile"><rect x="100" y="100" width="824" height="824" rx="186"/></clipPath></defs>' \
       f'<rect x="100" y="112" width="824" height="824" rx="186" fill="#000" opacity=".35" filter="url(#soft)"/>' \
       f'<g clip-path="url(#tile)"><g transform="translate(100 100) scale({824/1024})">{room}{art}</g></g>' \
       f'<rect x="101.5" y="101.5" width="821" height="821" rx="184.5" fill="none" stroke="#fff" stroke-opacity=".16" stroke-width="3"/>'
render(tile, 1024).save(APPS.parent / "mac-agent/MacDeck.icns")

# Android: separate layers, with the art inside the adaptive icon's safe zone.
res = APPS / "android/app/src/main/res/drawable-nodpi"
res.mkdir(parents=True, exist_ok=True)
render(room, 432).convert("RGB").save(res / "icon_background.png")
def safe(body):
    return f'<g transform="translate(205 202) scale(.6)">{body}</g>'
render(safe(art), 432).save(res / "icon_foreground.png")
# One color, so the pointer is cut out of the lid.
cut = f'<mask id="cut"><rect width="1024" height="1024" fill="#fff"/><path d="{ARROW}" stroke="#000" stroke-width="14" stroke-linejoin="round"/></mask>'
flat = f'{cut}<path d="{LID}" fill="#fff" mask="url(#cut)"/><path d="{BASE}" fill="#fff" opacity=".5"/>{light}'
render(safe(f'<g transform="translate(-61 -52) scale(1.12)">{flat}</g>'), 432).save(res / "icon_monochrome.png")

# Web app, and a flat copy for listings.
full.convert("RGB").save(HERE / "icon-1024.png")
full.convert("RGB").resize((512, 512), Image.LANCZOS).save(APPS.parent / "web-client/icons/icon-512.png")
