#!/usr/bin/env python3

from pathlib import Path
from PIL import Image, ImageDraw, ImageFont
from datetime import datetime
import argparse
import subprocess
import math
import os
import re

EXTENSIONS = {
    ".png", ".jpg", ".jpeg", ".webp",
    ".bmp", ".tiff", ".tif", ".gif", ".ico"
}

BG = "#F2EFE6"
INK = "#34483B"

parser = argparse.ArgumentParser(
    description="Herbarium recursive contact sheet exporter"
)
parser.add_argument("folder", nargs="?")
parser.add_argument("--output")
parser.add_argument("--columns", type=int, default=10)
parser.add_argument("--size", type=int, default=96)
parser.add_argument("--no-labels", action="store_true")
parser.add_argument("--tiled", action="store_true")
parser.add_argument("--max-per-sheet", type=int, default=200)
args = parser.parse_args()

if min(args.columns, args.size, args.max_per_sheet) < 1:
    parser.error("Columns, size and page limit must be positive.")

def choose_folder():
    try:
        return Path(subprocess.check_output(
            [
                "osascript", "-e",
                'POSIX path of (choose folder with prompt '
                '"Herbarium: Select a texture collection")'
            ],
            text=True
        ).strip())
    except subprocess.CalledProcessError:
        raise SystemExit("Cancelled.")

root = (
    Path(args.folder).expanduser()
    if args.folder else choose_folder()
).resolve()

if not root.is_dir():
    raise SystemExit("Selected folder does not exist.")

stamp = datetime.now().strftime("%Y%m%d-%H%M%S")

out = (
    Path(args.output).expanduser()
    if args.output else
    Path.home() / "Desktop" /
    f"Herbarium_{root.name}_{stamp}"
).resolve()

if out == root:
    raise SystemExit("Output must differ from source folder.")

out.mkdir(parents=True, exist_ok=True)

def font(size):
    try:
        return ImageFont.truetype(
            "/System/Library/Fonts/Supplemental/Arial.ttf",
            size
        )
    except OSError:
        return ImageFont.load_default()

TITLE = font(24)
LABEL = font(12)
SMALL = font(11)

def natural_key(value):
    return [
        int(x) if x.isdigit() else x.casefold()
        for x in re.split(r"(\d+)", str(value))
    ]

def preview(path, size):
    with Image.open(path) as source:
        im = source.convert("RGBA")

    if args.tiled:
        w, h = im.size
        tiled = Image.new("RGBA", (w*3, h*3))
        for y in range(3):
            for x in range(3):
                tiled.paste(im, (x*w, y*h))
        im = tiled

    scale = min(size/im.width, size/im.height)

    im = im.resize(
        (
            max(1, round(im.width*scale)),
            max(1, round(im.height*scale))
        ),
        Image.Resampling.NEAREST
    )

    canvas = Image.new("RGBA", (size, size), "#FAFAF6")
    d = ImageDraw.Draw(canvas)

    for y in range(0, size, 8):
        for x in range(0, size, 8):
            if (x//8 + y//8) % 2:
                d.rectangle(
                    (x, y, min(x+7,size-1), min(y+7,size-1)),
                    fill="#D8DDD4"
                )

    canvas.alpha_composite(
        im,
        ((size-im.width)//2, (size-im.height)//2)
    )

    return canvas.convert("RGB")

def wrap_label(draw, text, width):
    lines = []
    line = ""

    for char in text:
        if line and draw.textlength(
            line+char, font=LABEL
        ) > width:
            lines.append(line)
            line = char
        else:
            line += char

    if line:
        lines.append(line)

    if len(lines) > 3:
        lines = lines[:3]
        while lines[-1] and draw.textlength(
            lines[-1]+"...", font=LABEL
        ) > width:
            lines[-1] = lines[-1][:-1]
        lines[-1] += "..."

    return "\n".join(lines)

def make_sheet(files, folder, destination, page, total):
    size = args.size
    cols = min(args.columns, len(files))
    cell_w = size + 28
    cell_h = size + (62 if not args.no_labels else 20)

    rows = math.ceil(len(files)/cols)
    width = max(440, cols*cell_w+40)
    height = rows*cell_h+110

    if width*height > 100_000_000:
        raise ValueError(
            "Sheet too large; reduce --size or --max-per-sheet."
        )

    sheet = Image.new("RGB", (width,height), BG)
    draw = ImageDraw.Draw(sheet)

    rel = folder.relative_to(root)
    heading = root.name if rel == Path(".") else folder.name

    draw.text(
        (20,16), heading,
        font=TITLE, fill=INK
    )

    subtitle = (
        f"{rel} | {len(files)} images | "
        f"Page {page}/{total}"
    )

    draw.text(
        (20,49), subtitle,
        font=SMALL, fill="#788477"
    )

    draw.line(
        (20,73,width-20,73),
        fill="#CCD4C5", width=1
    )

    failures = []

    for i, path in enumerate(files):
        x = 20+(i%cols)*cell_w
        y = 88+(i//cols)*cell_h

        try:
            sheet.paste(preview(path,size),(x,y))
        except Exception as e:
            failures.append(f"{path}: {e}")
            draw.rectangle(
                (x,y,x+size-1,y+size-1),
                fill="#E6D2CC"
            )
            draw.text(
                (x+5,y+5),"Unreadable",
                font=SMALL,fill="#8B4545"
            )

        if not args.no_labels:
            label = wrap_label(
                draw,
                path.stem,
                cell_w-10
            )
            draw.multiline_text(
                (x,y+size+5),
                label,
                font=LABEL,
                fill=INK,
                spacing=2
            )

    sheet.save(destination)
    return failures

collections = []

for current, dirs, filenames in os.walk(
    root, followlinks=False
):
    folder = Path(current)

    dirs[:] = sorted(
        [
            d for d in dirs
            if not d.startswith(".")
            and (folder/d).resolve() != out
            and not (folder/d).is_symlink()
        ],
        key=natural_key
    )

    files = sorted(
        [
            folder/name
            for name in filenames
            if Path(name).suffix.lower() in EXTENSIONS
            and not name.startswith(".")
            and not name.lower().startswith("contact_sheet")
            and not (folder/name).is_symlink()
        ],
        key=lambda p: natural_key(p.name)
    )

    if files:
        collections.append((folder,files))

print(f"\nHerbarium: {root.name}")
print(f"Found {len(collections)} folders containing images.")
print(f"Found {sum(len(f) for _,f in collections)} images.\n")

sheets = 0
failures = []
manifest = []

for folder, files in collections:
    rel = folder.relative_to(root)
    destination = out / rel
    destination.mkdir(parents=True, exist_ok=True)

    pages = [
        files[i:i+args.max_per_sheet]
        for i in range(0,len(files),args.max_per_sheet)
    ]

    for i, page in enumerate(pages,1):
        filename = (
            "contact_sheet.png"
            if len(pages)==1 else
            f"contact_sheet_{i:03d}.png"
        )

        target = destination / filename

        try:
            failures.extend(
                make_sheet(
                    page,folder,target,i,len(pages)
                )
            )
            sheets += 1
            manifest.append(
                f"{target.relative_to(out)} | "
                f"{len(page)} images"
            )
            print(f"✓ {target.relative_to(out)}")
        except Exception as e:
            failures.append(f"{target}: {e}")
            print(f"✕ {target}: {e}")

(out/"manifest.txt").write_text(
    f"Source: {root}\n"
    f"Sheets: {sheets}\n\n"
    + "\n".join(manifest),
    encoding="utf-8"
)

if failures:
    (out/"errors.txt").write_text(
        "\n".join(failures),
        encoding="utf-8"
    )

print(f"\nHarvested {sheets} contact sheets.")
print(f"Errors: {len(failures)}")
print(f"Output: {out}")

subprocess.run(["open",str(out)])
