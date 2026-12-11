# Which boards work with which mod

Not every Asus board allows every mod. Two things decide it: **can the board run the mod**, and **can you get the modded image onto the chip**.

## Flash methods: the real limit

| Method | Modded images? | Which boards |
|---|---|---|
| EZ Flash (inside BIOS) | ❌ No. It checks the Asus signature. | All |
| USB BIOS Flashback | ✅ Yes | **Only boards with a Flashback button** (mostly mid/high-end and ROG). Check your manual. |
| AFU v3.05.04 with `/GAN` | ✅ Usually | All boards. Flash the stock `.CAP` first, then the modded image without its capsule. Riskiest method: it runs from Windows. See [basics.md](basics.md#afu-with-gan-boards-without-flashback). |
| Intel FPT from Windows | ⚠️ Usually blocked | BIOS region is normally write-protected on these boards |
| CH341A programmer | ✅ Always | Every board. Easiest when the chip is socketed. |

**If your board has no Flashback button, use AFU with `/GAN`, and keep a CH341A ready in case it goes wrong.**

## Mod × board matrix

✅ = supported (source checked) · 👥 = reported working by other users (not tested by this repo) · ➖ = not needed · ❌ = not possible · ❔ = unknown (check your manual / report it)

| Board | Official NVMe BIOS¹ | NVMe mod | Microcode | Fault bypass | coreboot² |
|---|---|---|---|---|---|
| **Z97-A** | ✅ 2205 | ➖ use official | ✅ | ✅ | ❌ |
| **Z97-K** | ✅ 2603 | ➖ use official | ✅ | ✅ | ❌ |
| **Z97-P** | ✅ 2801 | ➖ use official | ✅ | ✅ | ❌ |
| **Z97-PRO** | ✅ 2205 | ➖ use official | ✅ | ✅ | ❌ |
| **Z97-DELUXE** | ✅ 2205 | ➖ use official | ✅ | ✅ | ❌ |
| **H97-PRO** | ✅ 2801 | ➖ use official | ✅ | ✅ | ❌ |
| **H97M-E** | ✅ 2402 | ➖ use official | ✅ | ✅ | ❌ |
| Maximus VII Gene / Hero / Impact / Ranger | ❔ | ❔ check first | ✅ | ✅ | ✅ `maximus_vii_series` |
| Sabertooth Z97 Mark 1 | ❔ | ❔ check first | ✅ | ✅ | ❌ |
| **Z87-A** | ❌ none found | ✅ needed · 👥 [reported working](#community-reports) | ✅ | ✅ | ❌ |
| **Z87-PLUS** | ❌ none found | ✅ needed · 👥 [reported working](#community-reports) | ✅ | ✅ | ❌ |
| **Z87-PRO** | ❌ none found | ✅ needed · 👥 [reported working](#community-reports) | ✅ | ✅ | ❌ |
| **Z87-DELUXE** | ❌ none found | ✅ needed · 👥 [reported working](#community-reports) | ✅ | ✅ | ❌ |
| **Z87-K** | ❌ none found | ✅ needed | ✅ | ✅ | ✅ `z87-k` |
| **Maximus VI Hero** | ❔ | ✅ needed · 👥 [reported working](#community-reports) | ✅ | ✅ | ✅ `maximus_vi_hero` |
| Maximus VI Gene / Impact / Formula / Extreme | ❔ | ✅ likely needed | ✅ | ✅ | ✅ `maximus_vi_*` |
| Sabertooth Z87 | ❔ | ✅ likely needed | ✅ | ✅ | ❌ |
| **B85M-E** | ❌ none found | ✅ needed | ✅ | ✅ | ✅ `b85m-e` (16 MB chip) |
| B85M-G | ❌ none found | ✅ needed | ✅ | ✅ | ❌ |
| **H81M-K** | ❌ none found | ✅ needed | ✅ | ✅ | ✅ `h81m_k` |
| **H81M-C** | ❌ none found | ✅ needed | ✅ | ✅ | ✅ `h81m-c` |

¹ Asus BIOS release notes list "Support NVMe" from that version. The notes don't say "boot", so confirm it boots before relying on it. Source: each board's BIOS page on asus.com (`supportonly/<board>/helpdesk_bios`), checked December 2026.
² From the coreboot source tree (`src/mainboard/asus`), checked December 2026. According to coreboot, every coreboot-supported board above has a **socketed** BIOS chip.

Microcode and fault bypass are marked ✅ for all boards because they only touch parts every Aptio IV image has (the microcode file and the Setup variable). **Getting the image onto the chip** still depends on the flash methods table above.

## Community reports

These boards have NVMe-modded BIOS threads on the Win-Raid forum, where other users replied with their results. **This repo hasn't tested them**; the table only summarizes what the threads say (checked December 2026). All of them use the same recipe as [nvme-boot.md](nvme-boot.md): `NvmExpressDxe` inserted after `CSMCORE`, plus the 306C3 microcode updated from revision 19 to 28.

| Board | BIOS | Flashed with | What users report | Thread |
|---|---|---|---|---|
| Z87-PRO | 2103 | USB Flashback | NVMe install and boot without problems | [Win-Raid #33420](https://winraid.level1techs.com/t/33420) |
| Z87-A | 2103 | AFUWIN or AI Suite EZ Update (**no Flashback on this board**) | Works. One user bricked it with AI Suite and recovered with a CH341A. | [Win-Raid #33393](https://winraid.level1techs.com/t/33393) |
| Z87-DELUXE | 2103 | USB Flashback (manual page 2-12) | Stable NVMe boot drive with an i7-4770K | [Win-Raid #32419](https://winraid.level1techs.com/t/32419) |
| Z87-PLUS | 2103 | USB Flashback | Works; several users had to try other USB sticks before Flashback took the file | [Win-Raid #33032](https://winraid.level1techs.com/t/33032) |
| Maximus VI Hero | 1603 | Flashback, EZ Update | NVMe works, but **two users lost XMP / RAM overclock settings** | [Win-Raid #33357](https://winraid.level1techs.com/t/33357) |

Tried one of these? Add your result with a [board report](../CONTRIBUTING.md). A board moves from 👥 to "tested" once someone confirms it here.

## Not covered here

- Broadwell CPUs (i5-5675C, i7-5775C) only work on **9-series** boards (Z97/H97) with a BIOS that supports them. Adding microcode to an 8-series board won't make them work.
- Boards not in the table probably behave like their chipset siblings, but haven't been checked. Please report yours using [boards/_template.md](../boards/_template.md).
