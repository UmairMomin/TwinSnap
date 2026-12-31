# TwinSnap

A macOS menu bar app that pairs two windows so they come forward together, with a window switcher.

## Features

- **Pair windows:** focus a window and press Control+Option+P. Clicking either one brings both up.
- **Auto-pair** (optional): snap two windows side by side or stacked and they pair themselves.
- **Switch windows:** Option+Tab, or Command+Tab if you turn it on.
- **Window previews** (optional), six themes and a built-in animated guide.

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
SIGN_IDENTITY=- ./build.sh
```

The app is created at `build/TwinSnap.app`. Run the tests with `swift test`.

With `SIGN_IDENTITY=-` macOS asks for access again after each rebuild. Use your own code signing certificate name to avoid that.

## License

[GPL-3.0](LICENSE)
