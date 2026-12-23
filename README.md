# BootForge

Create bootable Windows installation USB drives on macOS — simply and safely.

1. Plug in a USB drive (only external USB drives are ever listed, including SD cards in a USB reader).
2. Choose a Windows installation `.iso` you are licensed to use.
3. Confirm you understand the drive will be erased, click **Write…**, and confirm again.

BootForge formats the drive as FAT32 (MBR or GPT) and copies the image's files unchanged.
If the image's `install.wim` is larger than 4 GB (FAT32's file limit), it is split into
`.swm` parts with [wimlib](https://wimlib.net) — install it first with `brew install wimlib`.

BootForge doesn't download Windows, doesn't modify Windows Setup and adds no setup tweaks or bypasses.
The resulting drive boots on UEFI PCs.

## Build

Requires macOS 14+ and Swift 6 (Xcode or Command Line Tools).

```bash
./scripts/build-app.sh   # → build/BootForge.app
./scripts/test.sh        # unit tests
```

---

BootForge is not affiliated with or endorsed by Microsoft. Windows is a trademark of Microsoft Corporation.
