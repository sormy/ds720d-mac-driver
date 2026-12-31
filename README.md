# Brother DS-720D driver for Mac

Use the Brother DS-720D scanner on Apple silicon Macs without Brother's app. It works in Image Capture, Preview
and other apps that can scan.

## What it supports

| | |
| --- | --- |
| Scanner | Brother DS-720D only |
| Mac | Apple silicon, macOS 14 or later (tested on macOS 26) |
| Color | Color, gray, black and white |
| Sides | One or both |
| Resolution | 300×300 or 300×600 dpi (shown as 300 and 600) |
| Paper | Up to 8.5 inches wide. Up to 32 inches long, or 16 inches for both sides |
| Long receipts | Yes, tested with a 12 inch receipt |

Not supported: true 600×600 dpi, calibration, 16-bit color.

## Install

1. Take any paper out of the scanner and plug it in.
2. Open **Terminal** and run:

   ```
   curl -L https://github.com/sormy/ds720d-mac-driver/releases/latest/download/ds720d-mac-driver.tar.gz | tar xz
   ./ds720d-mac-driver/install.sh
   ```

3. Enter your Mac password. You need an admin account.
4. Click **Allow** when macOS asks about a removable volume. The scanner pretends to be a USB disk. Your files
   are not read.

To update, run the same commands again.

### If macOS blocks it

The driver is not from the App Store and is not checked by Apple. macOS blocks such files when you download them
with a browser. Use the commands above, or unblock the unpacked folder first:

```
xattr -dr com.apple.quarantine ds720d-mac-driver
```

### Build it yourself

You need Swift 6 (`xcode-select --install`). In the source folder, run:

```
./Scripts/build.sh
./install.sh
```

## How to scan

1. Plug in the scanner and put in one sheet.
2. Open **Image Capture** and pick **Brother DS-720D**.
3. Choose color, resolution and paper size. For both sides, turn on **Duplex**.
4. Click **Scan**.

Use 300 dpi for most documents. 600 dpi is slower and only sharper along the length of the page. The scan
always has the length of your sheet, whatever paper size you pick. For receipts, a narrow size such as A6
avoids black space at the side.

## Problems

- **Blinking red light:** paper jam. Open the cover, take the sheet out, close the cover. This also happens if
  you plug the scanner in with paper inside.
- **Scanner not showing up:** check the cable, wait 10 seconds and reopen the app. Still missing?
  Install it again.
- **Brother's app can't find the scanner:** uninstall this driver first.

## Uninstall

```
./ds720d-mac-driver/install.sh --uninstall
```

## What gets installed

- `ds720d-relay`: a small helper that talks to the scanner over USB. It runs as root, and your account can
  start it without a password. It blocks firmware updates.
- `ds720d-agent`: runs in the background and makes the scanner available to apps on this Mac only.

## About

This driver was built by Claude Opus 5.6 in a few hours and tested on a real DS-720D on macOS Tahoe 26.

## License

[MIT](LICENSE)
