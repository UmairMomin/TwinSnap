<div align="center">

<img src="assets/logo.png" width="128" alt="TwinSnap logo: two capsule-shaped twins leaning together">

# TwinSnap

**Two windows that stick together, and a faster way to switch between all of them.**

![macOS 14+](https://img.shields.io/badge/macOS-14%2B-1D7A5C)
![Swift](https://img.shields.io/badge/Swift-AppKit-1D7A5C)
[![License: GPL-3.0](https://img.shields.io/badge/License-GPL--3.0-1D7A5C)](LICENSE)

[Features](#features) · [Install](#install) · [Privacy](#privacy) · [Build](#build-from-source)

<img src="assets/settings.png" width="760" alt="TwinSnap settings: pairing options and quick guide on the left, an animated demo of two paired windows on the right">

</div>

## Features

| | |
|---|---|
| **Pair windows** | Focus a window and press `Control` `Option` `P`. Clicking either one brings both up. |
| **Auto-pair** | Optional. Snap two windows side by side or stacked and they pair themselves. |
| **Resize together** | Change the split to 50/50, 60/40 or 70/30 and the pair stays. |
| **Switch windows** | `Option` `Tab`, or `Command` `Tab` if you turn it on. A pair shows as one tile. |
| **Previews** | Optional window thumbnails, as a panel or across the full screen. |
| **Themes** | Pine, Midnight, Graphite, Ocean, Plum and Ember. |

### The switcher

<img src="assets/switcher.png" width="760" alt="The window switcher, with a paired Inbox and Launch plan shown as one tile">

### A friendly first run

<img src="assets/welcome.png" width="760" alt="The welcome screen, with the two twins snapping together after access is granted">

## Install

Requires macOS 14 or later.

1. Download the app from [Releases](../../releases), unzip it and drag it to **Applications**. If there is no release yet, build it from source.
2. Open it. macOS blocks it the first time because it isn't notarised.
3. Go to **System Settings → Privacy & Security** and click **Open Anyway**.
4. Click **Allow access** in TwinSnap and follow the steps.

## Privacy

macOS warns that this access lets an app do almost anything. TwinSnap uses it to find, move and raise windows, and reads their titles and positions.

- It has no network code.
- It does not read what is inside your windows or record your typing.
- It saves only your settings.
- Screen Recording is requested only if you turn on previews, and the previews stay in memory.

## Build from source

Needs Xcode with the macOS 27.3 SDK or later.

```bash
SIGN_IDENTITY=- ./Scripts/build.sh
```

The app is created at `build/TwinSnap.app`. Run the tests with `swift test`.

With `SIGN_IDENTITY=-` macOS asks for access again after each rebuild. Use your own code signing certificate name to avoid that.

## License

[GPL-3.0](LICENSE)
