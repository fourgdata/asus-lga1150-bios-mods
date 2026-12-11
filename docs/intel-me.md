# Intel ME region

Every 8/9-series board has an Intel Management Engine (ME) region on the SPI chip, next to the BIOS. A broken ME region is a common reason a board powers on but never posts, or shuts down after about 30 minutes.

| Chipset | ME version | Firmware size |
|---|---|---|
| 8-series (Z87, H87, H81, B85) | ME 9.0 / 9.1 | 1.5 MB on consumer boards, 5 MB on Q-series and some business boards |
| 9-series (Z97, H97) | ME 9.1 | Same split |

Check yours with `MEInfoWin` from the Intel CSME System Tools v9 package (Win-Raid hosts them), or look at the ME region size in `check-image.ps1`.

## Symptoms of a bad ME region

- Board powers on, fans spin, no POST, after a bad flash or a cross-flash
- Fixed 30-minute shutdown (ME watchdog)
- Windows Device Manager shows the ME interface with a yellow mark, or MEInfo reports "firmware in recovery mode"
- Slow boot with a long pause before the logo

## Fixing it

1. **Use a clean ME region from the same board's stock BIOS.** Extract it from the Asus `.CAP` (cap-to-bin, then `ifdtool -x` or UEFITool's "Extract as is" on the ME region).
2. Keep your own **descriptor and GbE** regions. Only the ME region gets replaced.
3. Flash with a CH341A. AFU and EZ Flash don't write the ME region.
4. After the first boot, clear CMOS once so the ME and BIOS settings resync.

A clean ME region from the vendor image has no board-specific data, so swapping it is safe. Re-check sizes: a 5 MB ME won't fit a layout made for 1.5 MB.

## Updating ME firmware

Newer ME 9.x builds fix security issues (Intel SA-00086 and others). Use `FWUpdLcl` from the CSME System Tools v9 in Windows, with a matching firmware file (same version family and size). The Win-Raid "Intel Management Engine: Drivers, Firmware & System Tools" thread lists the latest builds.

## me_cleaner

[me_cleaner](https://github.com/corna/me_cleaner) can strip ME 9.x down to the parts needed to boot. It works on these chipsets according to its documentation, but results vary per board. Test with a CH341A ready and keep a full backup. coreboot users often run it during the build (see [coreboot.md](coreboot.md)).

## Sources

- Intel 8-series and 9-series PCH datasheets (region layout)
- Win-Raid forum, Intel ME thread (tools, firmware builds, size per chipset)
- me_cleaner README (supported versions)
