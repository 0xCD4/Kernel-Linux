#!/usr/bin/env python3
"""Cut the README pictures out of the full screens saved by docs/capture.sh.

    crop.py <directory with the full screens> <output directory>

One console cell is 16x32 pixels. A picture is a rectangle of whole cells from one screen. The
rectangle is pasted, unchanged, onto a canvas of the screen's own background colour that is
40 pixels larger on every side, and a one pixel frame is drawn around the canvas. No pixel of
the capture is altered.
"""
import hashlib
import sys
from pathlib import Path

from PIL import Image

CELL_W, CELL_H = 16, 32
PAD = 40
# picture name: (screen name, first row, number of rows, number of columns)
PICTURES = {
    "oops": ("oops", 0, 15, 116),
    "kcsan": ("kcsan", 0, 29, 116),
    "kaslr": ("kaslr", 0, 27, 116),
}
FRAME = {"light": (0xDC, 0xD7, 0xCC), "dark": (0x2F, 0x30, 0x34)}


def sha256(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def main():
    screens, out = Path(sys.argv[1]), Path(sys.argv[2])
    out.mkdir(parents=True, exist_ok=True)
    for name, (screen, row, rows, cols) in PICTURES.items():
        for theme in ("light", "dark"):
            source = screens / f"{screen}-{theme}.png"
            if not source.exists():
                continue
            full = Image.open(source).convert("RGB")
            box = (0, row * CELL_H, cols * CELL_W, (row + rows) * CELL_H)
            cut = full.crop(box)
            background = max(cut.getcolors(1 << 24))[1]
            canvas = Image.new("RGB", (cut.width + 2 * PAD, cut.height + 2 * PAD), background)
            canvas.paste(cut, (PAD, PAD))
            frame = FRAME[theme]
            for x in range(canvas.width):
                canvas.putpixel((x, 0), frame)
                canvas.putpixel((x, canvas.height - 1), frame)
            for y in range(canvas.height):
                canvas.putpixel((0, y), frame)
                canvas.putpixel((canvas.width - 1, y), frame)
            target = out / f"{name}-{theme}.png"
            canvas.save(target, optimize=True)
            print(f"{target.name} {canvas.width}x{canvas.height} box={box} sha256={sha256(target)}")
            print(f"  from {source.name} {full.width}x{full.height} sha256={sha256(source)}")


if __name__ == "__main__":
    main()
