#!/usr/bin/env python3
"""Regenerate 潮音's original iOS and macOS app icons with Pillow and CairoSVG."""
import io
import json
from pathlib import Path

import cairosvg
from PIL import Image, ImageFilter

CATALOG = Path(__file__).resolve().parents[1] / "Assets.xcassets"
ICONS = CATALOG / "AppIcon.appiconset"
INFO = {"author": "xcode", "version": 1}
SIZE = 2048


def render(body):
    svg = f'<svg viewBox="0 0 1024 1024" xmlns="http://www.w3.org/2000/svg">{body}</svg>'
    png = cairosvg.svg2png(bytestring=svg.encode(), output_width=SIZE, output_height=SIZE)
    return Image.open(io.BytesIO(png)).convert("RGBA")


def shadow(canvas, layer, radius, offset, color):
    opacity = layer.getchannel("A").filter(ImageFilter.GaussianBlur(radius * 2))
    shade = Image.new("RGBA", layer.size, color)
    shade.putalpha(opacity.point(lambda p: p * color[-1] / 255))
    canvas.alpha_composite(shade, dest=(0, offset * 2))


def artwork():
    field = render("""
    <linearGradient id="heat" x1=".35" y1="0" x2=".8" y2="1">
      <stop stop-color="#ff784d"/>
      <stop offset=".5" stop-color="#ff413f"/>
      <stop offset="1" stop-color="#d8135f"/>
    </linearGradient>
    <radialGradient id="dawn" cx=".05" cy=".12" r=".8">
      <stop stop-color="#ffbe76" stop-opacity=".87"/>
      <stop offset="1" stop-color="#ff9446" stop-opacity="0"/>
    </radialGradient>
    <radialGradient id="pink" cx="1" cy=".74" r=".79">
      <stop stop-color="#f73188" stop-opacity=".95"/>
      <stop offset="1" stop-color="#ff4b73" stop-opacity="0"/>
    </radialGradient>
    <rect width="1024" height="1024" fill="url(#heat)"/>
    <rect width="1024" height="1024" fill="url(#dawn)"/>
    <rect width="1024" height="1024" fill="url(#pink)"/>
    """)
    wave = render("""
    <linearGradient id="ink" x1="0" y1="0" x2=".2" y2="1">
      <stop stop-color="#ffffff"/>
      <stop offset=".6" stop-color="#fff9ed"/>
      <stop offset="1" stop-color="#ffe4cb"/>
    </linearGradient>
    <g stroke="url(#ink)" stroke-width="99" stroke-linecap="round" fill="none">
      <path d="M 191 517 C 324 517 282 698 390 698
               C 502 698 502 326 630 326 C 739 326 696 507 833 507"/>
    </g>
    <circle fill="#fff8e6" cx="339" cy="329" r="72"/>
    <circle fill="#fff3db" cx="685" cy="695" r="72"/>
    """)
    shadow(field, wave, 25, 17, (155, 0, 40, 85))
    field.alpha_composite(wave)
    return field


def mac_image(image):
    # Leave transparent margins for the Dock and draw a continuous corner.
    mask = render("""
    <path d="M512 100 H630 C779 100 820 105 873 155
             C922 206 924 268 924 394 V630 C924 779 919 820 869 873
             C818 922 756 924 630 924 H394 C245 924 204 919 151 869
             C102 818 100 756 100 630 V394 C100 245 105 204 155 151
             C206 102 268 100 394 100 Z" fill="white"/>
    """).getchannel("A")
    tile = Image.new("RGBA", image.size)
    tile.paste(image.resize((1648, 1648), Image.Resampling.LANCZOS), (200, 200))
    tile.putalpha(mask)
    canvas = Image.new("RGBA", image.size)
    shadow(canvas, tile, 15, 15, (16, 0, 10, 64))
    shadow(canvas, tile, 3, 3, (16, 0, 10, 40))
    canvas.alpha_composite(tile)
    return canvas


def write():
    ICONS.mkdir(exist_ok=True, parents=True)
    image = artwork()
    image.convert("RGB").resize((1024, 1024), Image.Resampling.LANCZOS).save(ICONS / "iOS.png")
    entries = [{"idiom": "universal", "platform": "ios", "size": "1024x1024", "filename": "iOS.png"}]
    mac = mac_image(image)
    for points in (16, 32, 128, 256, 512):
        for scale in (1, 2):
            pixels = points * scale
            name = f"Mac-{points}@{scale}x.png"
            mac.resize((pixels, pixels), Image.Resampling.LANCZOS).save(ICONS / name)
            entries.append({"idiom": "mac", "size": f"{points}x{points}",
                            "scale": f"{scale}x", "filename": name})
    for folder, data in ((CATALOG, {}), (ICONS, {"images": entries})):
        (folder / "Contents.json").write_text(
            json.dumps({**data, "info": INFO}, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    write()
