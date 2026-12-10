# Which boards work with which mod

Not every Asus board allows every mod. Two things decide it: **can the board run the mod**, and **can you get the modded image onto the chip**.

## Flash methods: the real limit

| Method | Modded images? | Which boards |
|---|---|---|
| EZ Flash (inside BIOS) | ❌ No. It checks the Asus signature. | All |
| USB BIOS Flashback | ✅ Yes | **Only boards with a Flashback button** (mostly mid/high-end and ROG). Check your manual. |
| AFUWIN / Intel FPT from Windows | ⚠️ Usually blocked | BIOS region is normally write-protected on these boards |
| CH341A programmer | ✅ Always | Every board. Easiest when the chip is socketed. |

**If your board has no Flashback button, you need a CH341A for any mod.**

## Mod × board matrix

✅ = supported (source checked) · ➖ = not needed · ❌ = not possible · ❔ = unknown (check your manual / report it)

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
| **Z87-A / Z87-PLUS / Z87-PRO / Z87-DELUXE** | ❌ none found | ✅ needed | ✅ | ✅ | ❌ |
| **Z87-K** | ❌ none found | ✅ needed | ✅ | ✅ | ✅ `z87-k` |
| Maximus VI Gene / Hero / Impact / Formula / Extreme | ❔ | ✅ likely needed | ✅ | ✅ | ✅ `maximus_vi_*` |
| Sabertooth Z87 | ❔ | ✅ likely needed | ✅ | ✅ | ❌ |
| **B85M-E** | ❌ none found | ✅ needed | ✅ | ✅ | ✅ `b85m-e` (16 MB chip) |
| B85M-G | ❌ none found | ✅ needed | ✅ | ✅ | ❌ |
| **H81M-K** | ❌ none found | ✅ needed | ✅ | ✅ | ✅ `h81m_k` |
| **H81M-C** | ❌ none found | ✅ needed | ✅ | ✅ | ✅ `h81m-c` |

¹ Asus BIOS release notes list "Support NVMe" from that version. The notes don't say "boot", so confirm it boots before relying on it. Source: each board's BIOS page on asus.com (`supportonly/<board>/helpdesk_bios`), checked December 2026.
² From the coreboot source tree (`src/mainboard/asus`), checked December 2026. According to coreboot, every coreboot-supported board above has a **socketed** BIOS chip.

Microcode and fault bypass are marked ✅ for all boards because they only touch parts every Aptio IV image has (the microcode file and the Setup variable). **Getting the image onto the chip** still depends on the flash methods table above.

## Not covered here

- Broadwell CPUs (i5-5675C, i7-5775C) only work on **9-series** boards (Z97/H97) with a BIOS that supports them. Adding microcode to an 8-series board won't make them work.
- Boards not in the table probably behave like their chipset siblings, but haven't been checked. Please report yours using [boards/_template.md](../boards/_template.md).
