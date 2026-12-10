# Basics: Asus 8/9-series BIOS

## File formats

| Format | What it is |
|---|---|
| `.CAP` | What Asus ships. An Asus capsule header (2048 bytes / `0x800`) followed by the BIOS image. |
| `.BIN` / `.ROM` | A raw dump of the SPI flash chip, which is what a hardware programmer reads and writes. |

On most of these boards the flash chip is **8 MB (64 Mbit)**, so:

- a full raw dump is `8,388,608` bytes
- a `.CAP` is `8,388,608 + 2,048 = 8,390,656` bytes

Convert between them with [`scripts/cap-to-bin.ps1`](../scripts/cap-to-bin.ps1) and [`scripts/bin-to-cap.ps1`](../scripts/bin-to-cap.ps1).

## Flash layout

Open an image in UEFITool and you'll see the Intel flash regions:

| Region | Contents | Notes |
|---|---|---|
| Descriptor | Region map and access permissions | Starts with signature `5A A5 F0 0F` at offset `0x10` |
| ME | Intel Management Engine firmware | Board-specific config; don't mix ME regions between boards |
| GbE | Onboard Intel LAN config **including your MAC address** | Only on boards with Intel LAN |
| BIOS | The UEFI firmware you'll be modding | DXE volumes, NVRAM, microcode, setup |

The vendor `.CAP` contains a clean BIOS but **not your board's identity**: MAC address, serial number, UUID and DMI data. Those only exist on your chip. That's why you always dump first.

## Getting the stock BIOS

1. Find your exact board on the Asus support site (for example "Z97-A", not "Z97-A/USB 3.1").
2. Download the **latest** BIOS. Some Z97 boards got official NVMe support in later releases, so check the changelog before modding.
3. Check it with [`scripts/check-image.ps1`](../scripts/check-image.ps1).

## Dumping your current BIOS

Do one of these before flashing anything:

- **Hardware (most reliable):** use a CH341A programmer with a SOIC8 clip, or pull the socketed DIP-8 chip if your board has one. Read it twice and compare the hashes.
- **Software:** AMI AFUWIN (`afuwin64 backup.rom /O`) or Intel FPT (`fptw64 -d backup.bin`). Either may refuse if the region is locked.

## Flashing a modded image

| Method | Accepts modded images? | Notes |
|---|---|---|
| EZ Flash (in BIOS) | Usually **no** | Checks the Asus capsule signature |
| USB BIOS Flashback | **Yes** | Only on boards with a Flashback button. Rename the `.CAP` to the name in your manual (BIOSRenamer does this), put it on a FAT32 USB stick and use the Flashback port. |
| AFUWIN / FPT | Sometimes | Often blocked by BIOS lock on Asus boards |
| CH341A programmer | **Yes** | Always works; it writes a raw `.BIN` directly to the chip |

## Golden rules

1. Dump first, hash it, and keep two copies.
2. Change one thing per flash.
3. Run `check-image.ps1` on every image before you flash it.
4. Write down what you changed in `boards/<your-board>.md`.
