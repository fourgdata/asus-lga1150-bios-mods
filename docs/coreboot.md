# Custom BIOS: coreboot on Asus LGA1150 boards

[coreboot](https://www.coreboot.org/) is open-source firmware that replaces the Asus BIOS completely. You build it yourself and flash it with a CH341A ([ch341a.md](ch341a.md)).

## Supported Asus LGA1150 boards

These are in the coreboot source tree (`src/mainboard/asus/`). Every one has a **socketed** BIOS chip, so you can pull it and put it in the programmer.

| Board | Chipset | Flash | coreboot dir |
|---|---|---|---|
| H81M-C | H81 | 8 MB, DIP-8 | `h81m-c` |
| H81M-K | H81 | 8 MB, DIP-8 | `h81m_k` |
| B85M-E | B85 | **16 MB**, DIP-16 | `b85m-e` |
| Z87-K | Z87 | 8 MB, DIP-8 | `z87-k` |
| Maximus VI Gene / Hero / Impact / Formula | Z87 | 8 MB, DIP-8 | `maximus_vi_*` |
| Maximus VI Extreme | Z87 | 8 MB, **2× DIP-8** | `maximus_vi_extreme` |
| Maximus VII Gene / Hero / Impact / Ranger | Z97 | 8 MB, DIP-8 | `maximus_vii_series` |

Not listed = not supported. That includes Z97-A, Z87-A and most other ATX boards. Porting coreboot to a new board is a big job.

> Checked against the coreboot `main` branch in December 2026. Always check the current tree and docs, because support changes.

## How it fits together

An 8 MB chip contains:

| Region | Where it comes from in a coreboot build |
|---|---|
| Descriptor | **Your** dump (extracted with `ifdtool`) |
| ME | **Your** dump. It's Intel's binary and can't be shipped here. |
| GbE | **Your** dump, so you keep your MAC address |
| BIOS | **coreboot**, built by you |

So the first step is always reading your chip with the CH341A.

## Build (Linux or WSL on Windows)

Use [`scripts/build-coreboot.sh`](../scripts/build-coreboot.sh):

```bash
# 1. Read your chip first (in Windows):  .\scripts\ch341a.ps1 read -File my-board-original.bin
# 2. In WSL / Linux:
./scripts/build-coreboot.sh h81m_k /mnt/c/path/to/my-board-original.bin
```

The script:
1. installs build dependencies (Debian/Ubuntu)
2. clones coreboot and builds its cross-compiler (slow the first time: 20-60 min)
3. splits your dump into regions with `ifdtool`
4. writes a starting config: your board, native RAM init, your descriptor/ME/GbE, and the **SeaBIOS** payload
5. opens `menuconfig` so you can review or change things
6. builds `build/coreboot.rom`

### Payload: SeaBIOS or UEFI

| Payload | Boots | Pick it when |
|---|---|---|
| SeaBIOS (default) | Legacy/MBR installs, Linux, older Windows | Simplest; most tested |
| EDK2 (UEFI) | Windows 10/11 in UEFI mode, NVMe boot | You want UEFI and NVMe. Choose it in `menuconfig` > *Payload*. |

### RAM init

Haswell boards can use coreboot's **native RAM init** (no blob). If memory training fails, rebuild with Intel's `mrc.bin` instead (see the coreboot Haswell docs). The Maximus VII uses the Broadwell MRC unless native RAM init is selected.

## Flash

The safest option is to write **only the BIOS region**, so the descriptor, ME and GbE on your chip stay untouched:

```powershell
.\scripts\ch341a.ps1 write -File coreboot.rom -BiosRegionOnly
```

To go back to Asus firmware, write your original dump:

```powershell
.\scripts\ch341a.ps1 write -File my-board-original.bin
```

## First boot checklist

- Use one stick of RAM in the slot the board manual recommends.
- No picture? Wait 1-2 minutes: native RAM training can be slow on first boot.
- Still nothing → flash the original dump back and check the build options.
- If it boots, please send your results ([boards/_template.md](../boards/_template.md)).
