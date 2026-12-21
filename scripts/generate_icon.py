#!/usr/bin/env python3
"""Generate Murmur's squircle app icon and .icns from a single 1024px master."""
from __future__ import annotations

import os
import subprocess
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
RESOURCES = ROOT / "Resources"
ICONSET = RESOURCES / "AppIcon.iconset"
ICNS = RESOURCES / "AppIcon.icns"
S = 1024


def lerp(a: tuple[int, int, int], b: tuple[int, int, int], t: float) -> tuple[int, int, int, int]:
    return tuple(int(round(a[i] + (b[i] - a[i]) * t)) for i in range(3)) + (255,)  # type: ignore[return-value]


def make_master() -> Image.Image:
    canvas = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    inset = 72
    radius = 230
    box = (inset, inset, S - inset, S - inset)

    # Soft contact shadow beneath the tile.
    shadow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    sd = ImageDraw.Draw(shadow)
    sd.rounded_rectangle((inset, inset + 26, S - inset, S - inset + 26), radius=radius, fill=(5, 12, 8, 130))
    shadow = shadow.filter(ImageFilter.GaussianBlur(30))
    canvas.alpha_composite(shadow)

    # Forest gradient tile.
    tile = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    td = ImageDraw.Draw(tile)
    top = (47, 75, 59)
    bottom = (13, 25, 19)
    td.rounded_rectangle(box, radius=radius, fill=top)
    gradient = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    gd = ImageDraw.Draw(gradient)
    for y in range(inset, S - inset + 1):
        t = (y - inset) / (S - 2 * inset)
        gd.line([(inset, y), (S - inset, y)], fill=lerp(top, bottom, t))
    mask = Image.new("L", (S, S), 0)
    ImageDraw.Draw(mask).rounded_rectangle(box, radius=radius, fill=255)
    tile.paste(gradient, (0, 0), mask)

    # One ember glow behind the fifth bar.
    glow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(glow).ellipse((480, 660, 840, 930), fill=(238, 111, 71, 124))
    glow = glow.filter(ImageFilter.GaussianBlur(95))
    glow.putalpha(Image.composite(glow.getchannel("A"), Image.new("L", (S, S), 0), mask))
    tile.alpha_composite(glow)

    # Fine concentric rings: the "room" around the voice.
    rings = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    rd = ImageDraw.Draw(rings)
    for diameter, alpha in ((800, 24), (680, 34)):
        x0 = (S - diameter) // 2
        y0 = (S - diameter) // 2
        rd.ellipse((x0, y0, x0 + diameter, y0 + diameter), outline=(186, 211, 192, alpha), width=5)
    tile.alpha_composite(rings)

    # Seven hand-tuned bars: uneven, soft, almost a breath in the middle.
    bars = [
        (690, (147, 179, 159)),
        (540, (177, 206, 186)),
        (390, (242, 235, 221)),
        (270, (247, 241, 228)),
        (355, (238, 111, 71)),
        (520, (245, 239, 224)),
        (705, (151, 183, 162)),
    ]
    widths = [70, 74, 78, 82, 82, 78, 70]
    gap = 28
    total = sum(widths) + gap * (len(widths) - 1)
    x = (S - total) / 2
    bar_layer = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    bd = ImageDraw.Draw(bar_layer)
    for (height, color), width in zip(bars, widths):
        y = (S - height) / 2 - 8
        bd.rounded_rectangle((x, y, x + width, y + height), radius=width / 2, fill=color + (255,))
        x += width + gap
    tile.alpha_composite(bar_layer)

    # A small ember spark above the right-hand side: the "voice" in the room.
    spark = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    sdw = ImageDraw.Draw(spark)
    sdw.ellipse((737, 231, 789, 283), fill=(238, 111, 71, 255))
    tile.alpha_composite(spark)

    # Subtle top-left bevel highlight.
    bevel = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(bevel).rounded_rectangle(box, radius=radius, outline=(255, 255, 255, 34), width=8)
    tile.alpha_composite(bevel)

    canvas.alpha_composite(tile)
    return canvas


def main() -> None:
    ICONSET.mkdir(parents=True, exist_ok=True)
    master = make_master()
    master_path = RESOURCES / "AppIcon-1024.png"
    master.save(master_path, "PNG")

    sizes = {
        "icon_16x16.png": 16,
        "icon_16x16@2x.png": 32,
        "icon_32x32.png": 32,
        "icon_32x32@2x.png": 64,
        "icon_128x128.png": 128,
        "icon_128x128@2x.png": 256,
        "icon_256x256.png": 256,
        "icon_256x256@2x.png": 512,
        "icon_512x512.png": 512,
        "icon_512x512@2x.png": 1024,
    }
    for name, px in sizes.items():
        master.resize((px, px), Image.Resampling.LANCZOS).save(ICONSET / name, "PNG")

    subprocess.run(["iconutil", "-c", "icns", str(ICONSET), "-o", str(ICNS)], check=True)
    print(f"Wrote {ICNS}")


if __name__ == "__main__":
    main()
