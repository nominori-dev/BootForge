<p align="center">
  <img src="docs/images/banner.png" alt="BootForge: Windows installation USB drives, made on your Mac.">
</p>

## Overview

BootForge is a small native Mac app that turns a Windows installation ISO into a bootable USB drive.
Choose a drive, choose your ISO, confirm, and write.

<p align="center">
  <img src="docs/images/window.png" width="588" alt="The BootForge window with the drive list, the image picker, format options and the erase confirmation switch">
</p>

- **Your Mac's disks stay safe.** Only external USB drives are listed, including SD cards in a USB reader.
  Internal disks and the startup disk never appear.
- **Nothing is erased by accident.** You confirm twice, and BootForge checks that it is still the same
  drive right before erasing it.
- **Your ISO stays as it is.** Files are copied unchanged. There are no setup tweaks, bypasses or downloads.
- **Native and simple.** Built with SwiftUI, and no administrator password needed.

The finished drive is FAT32 and is made for PCs that start with UEFI.

> [!NOTE]
> FAT32 can't hold files of 4 GB or more. If your ISO's `install.wim` is that large, BootForge splits it into
> `.swm` parts, a format Windows Setup reads. This needs [wimlib](https://wimlib.net): `brew install wimlib`

## Download

Finished versions will appear on the [Releases](https://github.com/nominori-dev/BootForge/releases) page.

> [!IMPORTANT]
> **There is no release yet.** BootForge isn't signed or notarized by Apple, and so far it has only been
> tested on one real PC. Until then, you can build it yourself and try it on a USB drive you can spare.

### Build from source

You need macOS 14 or later and Swift 6, from Xcode or the Command Line Tools.

```bash
./scripts/build-app.sh   # creates build/BootForge.app
./scripts/test.sh        # runs the tests
```

## License

BootForge is available under the [MIT License](LICENSE). It covers BootForge's own code, not Windows or your ISO.

---

<sub>BootForge is not affiliated with or endorsed by Microsoft. Windows is a trademark of Microsoft Corporation.
Use only installation images you are licensed to use.</sub>
