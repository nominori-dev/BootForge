# BootForge

Native macOS app (SwiftUI, macOS 14+) that writes **Windows installation ISOs** to USB drives — the
macOS counterpart of Rufus for this one job. Linux ISOs are out of scope (plenty of tools exist).

## Build & test

```bash
swift build                 # debug build
./scripts/test.sh           # unit tests (swift-testing; works with Command Line Tools only)
./scripts/build-app.sh      # release build/BootForge.app (ad-hoc signed; SIGN_IDENTITY=… for Developer ID)
```

There is no Xcode project: SwiftPM only. `swift run BootForge` also works for quick checks.

## Architecture — keep the layers strict

| Target | Role | May import |
|---|---|---|
| `BootForgeCore` | Business logic, safety policy, models, `SystemOperations` protocol. **No `Process`, no file I/O, no DiskArbitration.** | Foundation |
| `BootForgeSystem` | `LiveSystem` (diskutil, hdiutil, wimlib, file copy), `DiskWatcher` (DiskArbitration), `Shell`. Thin wrappers only — **no decisions** here. | Core |
| `BootForge` | SwiftUI views, `AppModel`, wiring. | Core, System |

New low-level calls go into `SystemOperations` + `LiveSystem` and get a fake in `FlasherTests`.
Any new rule about *what* is allowed belongs in Core and needs a test.

## Safety rules (non-negotiable)

- Only `DiskSafetyPolicy` decides which disks are listed: whole, external, physical, writable,
  bus = USB or Secure Digital, not the startup disk, 4 GB – 2 TB. Never widen this casually
  (e.g. Thunderbolt/NVMe external SSDs are deliberately excluded).
- `Flasher` must do every check that can fail **before** `eraseDisk`, and must call
  `DiskScanner.reverify` (fingerprint: id, name, size, bus, IORegistry name and entry ID) immediately before it.
  `FlasherTests` guard this ordering — keep them green.
- UX double check: the acknowledgement toggle (reset whenever drive or image changes) **and** a
  destructive confirmation alert with Cancel as the default. Stopping or quitting mid-write asks too.
- `existingMount`/attach: reuse an ISO the user already has open and never detach it. Attach, detach and
  eject run in their own tasks so that Stop can't cancel the cleanup.
- Never run commands through a shell; `Shell.run` passes argv directly.
- No root / privileged helper: macOS lets the console user erase external drives with diskutil.
  Not sandboxed (diskutil can't run in the App Sandbox) → distribute via Developer ID + notarization,
  not the Mac App Store.

## Legal / compliance boundaries

- Never download, bundle, store or cache Microsoft files, ISOs, keys or boot code.
- Copy the user's ISO contents byte-for-byte. The **only** transformation is splitting an
  `install.wim` > 4 GiB into `.swm` parts (a format Windows Setup supports) via the user-installed
  `wimlib-imagex` (GPL — called as an external tool, never bundled or linked).
- **No Windows Setup customisation**: no TPM/Secure Boot/RAM bypass, no skipping OOBE, no local/offline
  account tricks, no `autounattend.xml`, no registry edits. Feature requests for these are out of scope.
- No legacy-BIOS boot code (would mean writing Microsoft's MBR/PBR code). Output is UEFI-bootable FAT32.
- Always partition as MBR. diskutil's GPT layout puts an empty EFI partition first, which gave “no boot device” on a real PC.
- Don't use Microsoft logos; mention "Windows" only descriptively, keep the non-affiliation notice.
- Don't copy code from Rufus (GPLv3) or other projects.
- BootForge is MIT licensed: don't add GPL code or link GPL libraries.

## Apple HIG notes

Single-window utility (`Window` scene, quits on last window close), grouped `Form`, system controls only,
destructive buttons marked `role: .destructive`, Cancel as default, SF Symbols with accessibility labels,
typographic quotes and ellipses in UI strings ("Write…", "Choose…").

## Icon

`Resources/AppIcon.svg` is the master (1024 pt canvas, 824 pt tile). After editing it, run
`swift scripts/make-icon.swift` to regenerate `AppIcon.icns` (app) and `AppIcon.png` (docs without SVG support).
Colours: forge gradient `#FFB238` → `#EE3F1C`, white stick. Never add the USB trident or Windows logo (trademarks).

README images are in `docs/images`: `banner.png` (made from the icon) and `window.png` (a real screenshot; replace it when the UI changes).

## Not done yet

Developer ID signing + notarization, localisation, testing on more PCs (one x64 PC installed fine so far).

The repo is public: commit as `nominori-dev` with the GitHub noreply address, never a personal name or email.
