# Asus LGA1150 BIOS Mods

Research notes and helper scripts for modifying the BIOS on older **Asus Intel 8-series and 9-series motherboards** (LGA1150: Z87, H87, B85, H81, Z97, H97). These boards use AMI Aptio IV UEFI firmware.

| Mod | What it does | Guide |
|---|---|---|
| NVMe boot | Adds an NVMe driver so the board can boot Windows from an NVMe SSD | [docs/nvme-boot.md](docs/nvme-boot.md) |
| Microcode updates | Updates CPU microcode for Haswell, Haswell Refresh, Devil's Canyon, Broadwell and Xeon E3 v3 | [docs/microcode.md](docs/microcode.md) |
| Recovery | Rebuilds a dead or corrupt BIOS from a dump or a vendor image, and keeps your MAC, serial and UUID | [docs/recovery.md](docs/recovery.md) |
| Binning | Like factory CPU binning: runs a damaged CPU on its working cores by switching off the bad cores or Hyper-Threading | [docs/binning.md](docs/binning.md) |
| Auto-binning | A UEFI driver that tests every core at boot and bins the CPU by itself (untested code) | [docs/auto-binning.md](docs/auto-binning.md) |
| CH341A rewrite | Reads, writes and verifies the chip with a programmer, safely | [docs/ch341a.md](docs/ch341a.md) |
| Custom BIOS (coreboot) | Replaces the Asus firmware with open-source coreboot on supported boards | [docs/coreboot.md](docs/coreboot.md) |
| Intel ME repair | Fixes boot loops and 30-minute shutdowns caused by a bad ME region | [docs/intel-me.md](docs/intel-me.md) |

**Check [docs/compatibility.md](docs/compatibility.md) first** to see which mods your board supports and how you can flash it. Not every Asus board allows every mod.

Then read [docs/basics.md](docs/basics.md). It covers the file formats, the flash layout and how to get a modded image onto the board.

Want to know what the bytes mean? [docs/binary-layout.md](docs/binary-layout.md) maps the chip down to each field.

Stuck? See [docs/troubleshooting.md](docs/troubleshooting.md) and the [FAQ](docs/faq.md).

## Status: untested research

These guides are put together from public documentation, tool READMEs and community write-ups (see [docs/sources.md](docs/sources.md)). **None of it has been tested on a real board by this repo yet.** Win-Raid users report the NVMe mod working on the Z87-A, Z87-PLUS, Z87-PRO, Z87-DELUXE and Maximus VI Hero ([details](docs/compatibility.md#community-reports)). File names, menu names and offsets can differ between models and BIOS versions, so check everything against your own board.

If you own one of these boards and try a mod, please send a board report (see [CONTRIBUTING.md](CONTRIBUTING.md)). Confirmed results go in [boards/](boards/).

## ⚠️ Read this first

- **Flashing a modified BIOS can brick your board.** Always dump your current BIOS first, and have a way to recover, such as USB BIOS Flashback or a CH341A programmer.
- **This repo contains no Asus BIOS images.** Download the official BIOS for your exact board from Asus, then apply the mods yourself. Don't upload vendor images or third-party binaries here.
- Everything here is provided as-is. You are responsible for what you flash.

## Repo layout

```
docs/      guides for each mod
scripts/   helpers: CAP <-> BIN, image checks, microcode list, MAC fix, CH341A, coreboot
samples/   fake test images for practising (never flash them)
microcode/ Intel microcode for 306C3 and 40671 (Intel license)
boards/    per-board notes: chip, flash method, what has been tested
firmware/  AutoBin UEFI driver source (EDK2)
tests/     test suite: builds the samples and checks every script
```

## Scripts

| Script | What it does |
|---|---|
| `scripts/check-image.ps1` | Checks an image before flashing: size, descriptor, regions, MAC, blank areas |
| `scripts/cap-to-bin.ps1` | Asus `.CAP` → raw `.bin` for programmers |
| `scripts/bin-to-cap.ps1` | Raw `.bin` → `.CAP` for USB BIOS Flashback |
| `scripts/ch341a.ps1` | CH341A read (twice, compared), write (with backup and verify), verify |
| `scripts/microcode-info.ps1` | Lists microcode in a file or BIOS image: CPUID, revision, date, checksum |
| `scripts/set-mac.ps1` | Writes your MAC into the GbE region and fixes its checksum |
| `scripts/descriptor-info.ps1` | Decodes the flash descriptor: regions, SPI clocks, access rights, lock status, straps |
| `scripts/fv-list.ps1` | Walks the UEFI volumes and lists every FFS file with GUID, name and checksum status |
| `scripts/autobin-config.ps1` | Sets the board offsets and mode inside the AutoBin driver |
| `scripts/make-ffs.ps1` | Wraps a UEFI driver (.efi) into an FFS file for UEFITool / MMTool |
| `scripts/autobin-log.ps1` | Reads what AutoBin found on the last boot, from Windows |
| `scripts/build-coreboot.sh` | Builds coreboot for a supported board, using regions from your own dump (Linux/WSL) |

Practise first with the fake images in [samples/](samples/). Run all tests with `powershell -ExecutionPolicy Bypass -File tests\run-tests.ps1` (44 checks).

## Boards

Tested boards are listed in [boards/](boards/). To add yours, copy [boards/_template.md](boards/_template.md).

## Tools used

| Tool | Used for |
|---|---|
| [UEFITool](https://github.com/LongSoft/UEFITool) | Inspecting and editing UEFI images (use **0.28.0** to insert or replace; the NE versions can only view) |
| [UBU (UEFI BIOS Updater)](https://winraid.level1techs.com/) | Automatic microcode and option ROM updates on Aptio IV |
| [IFRExtractor-RS](https://github.com/LongSoft/IFRExtractor-RS) | Finding hidden setup options and their variable offsets |
| BIOSRenamer (bundled with Asus BIOS downloads on Flashback boards) | Naming files correctly for USB BIOS Flashback |
| CH341A + SOIC8 clip, [flashrom](https://www.flashrom.org/) | Hardware flashing and recovery |
| [coreboot](https://www.coreboot.org/) | Open-source replacement firmware |

## License

Docs and scripts: [MIT](LICENSE). Third-party tools and firmware keep their own licenses.
