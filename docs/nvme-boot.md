# NVMe boot on Asus 8/9-series

Out of the box, many Z87/H87/B85/Z97/H97 boards can see an NVMe SSD (on a PCIe adapter or the M.2 slot) but can't **boot** from it, because the firmware has no NVMe driver. This mod adds one.

> First check [compatibility.md](compatibility.md): Z97-A/K/P/PRO/DELUXE, H97-PRO and H97M-E got official NVMe support from Asus, so on those boards just flash the official update. 8-series boards (Z87, B85, H81) need this mod.

## What you need

- Stock BIOS (`.CAP`) for your board, plus your own dump (see [basics.md](basics.md))
- An insertion tool, either:
  - [UEFITool **0.28.0**](https://github.com/LongSoft/UEFITool/releases/tag/0.28.0) (free; the NE versions can't insert files), or
  - AMI **MMTool 4.50.0.23** (5.0.0.7 if 4.50 has trouble). Most Win-Raid Aptio IV mods use it. It isn't freely distributed by AMI.
- An NVMe DXE driver in `.ffs` form, from Win-Raid's [NVMe HowTo thread](https://winraid.level1techs.com/t/30901) (not included in this repo):
  - `NvmExpressDxe_5.ffs` (18 KB): the recommended one for boards without native NVMe support
  - `NvmExpressDxe_Small.ffs` (6 KB): for BIOSes with too little free space in the DXE volume
- An NVMe SSD, and an M.2-to-PCIe adapter if your board has no M.2 slot

## Steps

1. **Open the stock image** in UEFITool 0.28.0 (`File > Open image file`).
2. **Find the right DXE volume.** Search (`Ctrl+F`, text) for `CSMCORE`. The volume that contains it is the main DXE volume.
3. **Insert the driver.** Right-click the **last DXE driver** in that volume, choose `Insert after...` and select `NvmExpressDxe_*.ffs`.
4. **Save** as a new file, for example `Z97A-nvme.CAP`. Don't overwrite the original.
5. **Check the result:** reopen it in UEFITool and confirm the new file sits in the volume with no errors, then run `scripts/check-image.ps1` and `scripts/fv-list.ps1 -Path modded.bin -Find 5BE3BDF4-53CF-46A3-A6A9-73C34A6E5EE3`. The NVMe driver should be listed with both checksums OK. (If your `.ffs` uses a different GUID, search for that one.)
6. **Compare pad files.** Rarely, the insertion tool moves or changes a pad file (hidden filler) in the DXE volume. Open the original and modded images side by side in UEFITool: apart from the new NVMe file, the DXE volume should look the same.
7. **Flash** using USB BIOS Flashback, AFU or a programmer (see [basics.md](basics.md#flashing-a-modded-image)).

With MMTool instead of UEFITool: select `CSMCORE` to see its volume number in "Vol. Index", then use the Insert tab with that volume and the `.ffs` file.

## BIOS settings after flashing

- **Boot > CSM:** set `Launch CSM` to Disabled, or set the boot device control to UEFI-only.
- **Boot > Secure Boot > OS Type:** `Other OS`
- Install **Windows 10/11 in UEFI mode**. The installer USB stick must also boot in UEFI mode.
- After installing, the NVMe drive shows up as `Windows Boot Manager` in the boot order.
- Do a **clean install** with only the NVMe drive connected. Cloning an old legacy (MBR) install onto the NVMe drive is the most common reason it won't boot (see the Z87-PRO thread in [compatibility.md](compatibility.md#community-reports)).

## No-mod alternative: boot through Clover

If you don't want to touch the BIOS at all, Win-Raid's [Clover-EFI guide](https://winraid.level1techs.com/t/31665) puts a small boot loader on a USB stick (or SD card) that loads the NVMe driver and then starts Windows from the NVMe drive.

- **Zero brick risk:** the BIOS stays stock.
- Boots a little slower, and the USB stick has to stay plugged in.
- Its original author has been inactive for a long time, so read the thread's latest posts first.

## Troubleshooting

| Symptom | Likely cause |
|---|---|
| Drive missing in the installer | Installer booted in legacy mode. Boot the USB stick's `UEFI:` entry. |
| No `Windows Boot Manager` after install | CSM still enabled, or driver inserted in the wrong volume |
| Flashback light blinks then stops, nothing changes | Wrong file name, the stick isn't FAT32, or you used a USB port that isn't the Flashback port |
| Volume too full to insert | Use `NvmExpressDxe_Small.ffs` (6 KB). If it still doesn't fit, free space by removing unused option ROMs (only modules you know you don't need). |
| RAM overclock / XMP lost after flashing | Reported on a modded Maximus VI Hero BIOS. Re-enter the settings; if they don't stick, rebuild the mod from the stock BIOS with only the NVMe file added. |
