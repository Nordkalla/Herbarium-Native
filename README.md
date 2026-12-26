<p align="center">
  <img src="Assets/Herbarium.png" width="160" alt="Herbarium icon">
</p>

<h1 align="center">Herbarium</h1>

<p align="center">
  <a href="LICENSE">
    <img src="https://img.shields.io/badge/License-PolyForm%20Noncommercial-819477" alt="PolyForm Noncommercial License">
  </a>
</p>


<p align="center">
  <i>A field guide to your texture collections.</i>
</p>

Herbarium is a native macOS application for browsing,
organising, reviewing and composing sheets from image
and texture collections.

Designed for pixel artists, game developers, texture
artists and anyone who needs to organise visual assets.

## Features

- Native SwiftUI interface
- Recursive folder browsing
- Multiple image formats
- Persistent collections and virtual groups
- Multi-selection and drag ordering
- Image inspection and tiled previews
- Review statuses and annotations
- Interactive contact sheet composition
- PNG contact sheet export
- Standalone recursive contact sheet generator

## Requirements

- macOS 13 or later
- Swift 5.9 or later
- Xcode Command Line Tools

## Build

```sh
git clone https://github.com/Nordkalla/Herbarium-Native.git
cd Herbarium-Native
chmod +x build-app.sh
./build-app.sh
```

The application bundle is generated in `dist/`.

## Gallery controls

| Action | Shortcut |
|---|---|
| Select texture | Click |
| Deselect sole selection | Click again |
| Toggle individual selection | Command-click |
| Select range | Shift-click |
| Select all visible textures | Command-A |
| Clear selection | Escape |
| Reorder textures | Drag and drop |
| Compose contact sheet | Right-click selection |

## Recursive contact sheets

The optional Python utility generates contact sheets
for every image-containing folder in a directory tree.

```sh
cd Herbarium-Native
python3 -m venv .venv-tools
source .venv-tools/bin/activate
pip install -r requirements-tools.txt
python tools/contact_sheets.py
```

A folder picker will appear. Alternatively, pass a
directory as a command-line argument.

```sh
python tools/contact_sheets.py --columns 8 --size 128
python tools/contact_sheets.py --tiled
python tools/contact_sheets.py --no-labels
python tools/contact_sheets.py --help
```

Generated sheets mirror the source directory hierarchy
in a separate output directory.

## Privacy

Herbarium operates locally. Imported artwork is referenced
rather than uploaded to an external service. Collections
and annotations remain on the user's machine.

No personal artwork, collections or generated contact
sheets are included in this repository.

## Development

Herbarium is an independent, AI-assisted software project
built by akta.

The application is under active development.


## License

Herbarium is licensed under the
[PolyForm Noncommercial License 1.0.0](LICENSE).

Personal and other permitted noncommercial use,
modification, and redistribution are welcome,
subject to the license terms.

Commercial use is not granted under this license.
