# Brother DS-720D driver for Mac

[![Build](https://github.com/sormy/ds720d-mac-driver/actions/workflows/build.yml/badge.svg)](https://github.com/sormy/ds720d-mac-driver/actions/workflows/build.yml)
[![Release](https://img.shields.io/github/v/release/sormy/ds720d-mac-driver)](https://github.com/sormy/ds720d-mac-driver/releases/latest)
![macOS 10.15+](https://img.shields.io/badge/macOS-10.15%2B-blue)
![Apple silicon and Intel](https://img.shields.io/badge/Mac-Apple%20silicon%20%7C%20Intel-blue)
[![License: MIT](https://img.shields.io/badge/license-MIT-green)](LICENSE)

Use the Brother DS-720D scanner on your Mac without Brother's app. It works in Image Capture, Preview
and other apps that can scan.

## What it supports

| | |
| --- | --- |
| Scanner | Brother DS-720D only |
| Mac | Intel with macOS 10.15.4 or later, Apple silicon with macOS 11 or later (tested on Apple silicon with macOS 26) |
| Color | Color, gray, black and white |
| Sides | One or both |
| Resolution | 150, 200, 300 and 600 dpi |
| Cropping | Pages are trimmed to the paper, in length and width |
| Paper | Up to 8.5 inches wide. Up to 32 inches long, or 16 inches for both sides |
| Long receipts | Yes, tested with a 12 inch receipt |

The scanner itself only has 300×300 and 300×600 dpi. 150 and 200 dpi are scaled down from 300 to make smaller
files, and 600 dpi is only sharper along the length of the page. Color is 24-bit, the most the scanner puts out.
Calibration is not supported.

## Install

1. Download [ds720d-mac-driver.pkg](https://github.com/sormy/ds720d-mac-driver/releases/latest/download/ds720d-mac-driver.pkg)
   and double-click it.
2. macOS blocks it the first time. [Unblock it](#why-macos-blocks-the-installer).
3. Follow the installer. You need an admin account.
4. Take any paper out of the scanner and plug it in.
5. Click **Allow** if macOS asks about a removable volume during your first scan. The scanner pretends to be a
   USB disk. Your files are not read.

To update, install the new version over the old one.

If you prefer Terminal, this does the same, and macOS does not block it:

```
curl -LO https://github.com/sormy/ds720d-mac-driver/releases/latest/download/ds720d-mac-driver.pkg
sudo installer -pkg ds720d-mac-driver.pkg -target /
```

### Why macOS blocks the installer

The installer is not signed, because that needs a paid Apple developer account. macOS then says that it cannot
check it for malware. If you trust this project, unblock it once:

- **macOS 15 or later:** double-click the installer and close the warning. Open **System Settings >
  Privacy & Security**, scroll down and click **Open Anyway**.
- **macOS 14 or earlier:** right-click the installer, choose **Open**, then click **Open** again.

If you would rather not trust a download, build it yourself.

### Build it yourself

You need Swift 6 (`xcode-select --install`). In the source folder, run:

```
./Scripts/package.sh
sudo installer -pkg ds720d-mac-driver.pkg -target /
```

## How to scan

1. Plug in the scanner and put in one sheet.
2. Open **Image Capture** and pick **Brother DS-720D**.
3. Choose color, resolution and paper size. For both sides, turn on **Duplex**.
4. Click **Scan**.

Use 300 dpi for most documents. 600 dpi is slower. For receipts and other small paper, keep the paper size at
A4 or US Letter: the scan is trimmed to the paper.

Preview and Image Capture show the page when the scan is done, not while the paper moves. They do this for every
scanner with a paper feeder.

## Problems

- **Blinking red light:** paper jam. Open the cover, take the sheet out, close the cover. This also happens if
  you plug the scanner in with paper inside.
- **Scanner not showing up:** check the cable, wait 10 seconds and reopen the app. Still missing?
  Install it again.
- **A disk called NO NAME:** that is the scanner. It is empty, and it disappears while you scan.
- **Brother's app can't find the scanner:** close Image Capture or Preview first.

## Uninstall

```
sudo "/Library/Image Capture/Devices/Brother DS-720D.app/Contents/Resources/uninstall.sh"
```

## What gets installed

- `Brother DS-720D.app` in `/Library/Image Capture/Devices`: the driver. macOS starts it when an app opens the
  scanner, and stops it afterwards. Nothing runs in the background.
- `ds720d-relay` in `/Library/PrivilegedHelperTools`: a small helper that talks to the scanner over USB. It runs
  as root, and every account on the Mac can start it without a password. It only accepts the commands that
  scanning needs, so it cannot change the scanner's firmware.

## Alternatives

Three other free projects for this scanner, compared from their code and documentation on December 31, 2026:

| | This driver | [ds720d-airscan](https://github.com/frugonn-gamin/ds720d-airscan) | [ds720d-macos](https://github.com/Korben00/ds720d-macos) | [brother-portable-scanner-macos](https://github.com/10YAR/brother-portable-scanner-macos) |
| --- | --- | --- | --- | --- |
| Works in Image Capture and Preview | Yes | Yes | Yes | No, only in its own app |
| How the Mac sees it | USB scanner | Network scanner | USB scanner | Not as a scanner |
| Always running | Nothing | Three small programs | Nothing | Nothing |
| Oldest macOS | 10.15.4 on Intel, 11 on Apple silicon | 11 | 14 | 14 |
| Resolution | 150, 200, 300, 600 dpi | 150, 200, 300, 600 dpi | 300 dpi | 150, 200, 300 dpi |
| Color modes | Color, gray, black and white | Color, gray, black and white | Color | Color, gray, black and white |
| Trims to the paper | Yes | Yes | Yes | Yes |
| What it can do as root | Only the commands needed to scan | Any command except one for firmware | Only preparing the USB connection | Only preparing the USB connection |
| Admin password | Once, to install | Once, to install | Once, to install | Each time you plug in the scanner, or once |
| Scan interrupted | Keeps the part already scanned | Drops the sheet | Drops the sheet | Drops the sheet |
| Download | macOS warns, not signed | macOS warns, not signed | Signed and approved by Apple | macOS warns, not signed |
| Status | Released | Released | Experimental preview | Released, DS-720D support is experimental |

## About

This driver was built by Claude Opus 5.6 in a few hours and tested on a real DS-720D on macOS Tahoe 26.

## License

[MIT](LICENSE)
