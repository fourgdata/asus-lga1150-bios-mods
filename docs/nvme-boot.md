# NVMe boot on Asus 8/9-series

Out of the box, many Z87/H87/B85/Z97/H97 boards can see an NVMe SSD (on a PCIe adapter or the M.2 slot) but can't **boot** from it, because the firmware has no NVMe driver. This mod adds one.

> First check [compatibility.md](compatibility.md): Z97-A/K/P/PRO/DELUXE, H97-PRO and H97M-E got official NVMe support from Asus, so on those boards just flash the official update. 8-series boards (Z87, B85, H81) need this mod.

## What you need

- Stock BIOS (`.CAP`) for your board, plus your own dump (see [basics.md](basics.md))
- [UEFITool **0.28.0**](https://github.com/LongSoft/UEFITool/releases/tag/0.28.0). The NE versions can't insert files.
- An NVMe DXE driver in `.ffs` form: `NvmExpressDxe` from EDK2. Win-Raid's "NVMe mod" thread has ready-made `.ffs` files. Get it there; it isn't included in this repo.
- An NVMe SSD, and an M.2-to-PCIe adapter if your board has no M.2 slot

## Steps

1. **Open the stock image** in UEFITool 0.28.0 (`File > Open image file`).
2. **Find the right DXE volume.** Search (`Ctrl+F`, text) for `CSMCORE`. The volume that contains it is the main DXE volume.
3. **Insert the driver.** Right-click the **last DXE driver** in that volume, choose `Insert after...` and select `NvmExpressDxe_*.ffs`.
4. **Save** as a new file, for example `Z97A-nvme.CAP`. Don't overwrite the original.
5. **Check the result:** reopen it in UEFITool and confirm the new file sits in the volume with no errors, then run `scripts/check-image.ps1` and `scripts/fv-list.ps1 -Path modded.bin -Find 5BE3BDF4-53CF-46A3-A6A9-73C34A6E5EE3`. The NVMe driver should be listed with both checksums OK. (If your `.ffs` uses a different GUID, search for that one.)
6. **Flash** using USB BIOS Flashback or a programmer (see [basics.md](basics.md)).

## BIOS settings after flashing

- **Boot > CSM:** set `Launch CSM` to Disabled, or set the boot device control to UEFI-only.
- **Boot > Secure Boot > OS Type:** `Other OS`
- Install **Windows 10/11 in UEFI mode**. The installer USB stick must also boot in UEFI mode.
- After installing, the NVMe drive shows up as `Windows Boot Manager` in the boot order.

## Troubleshooting

| Symptom | Likely cause |
|---|---|
| Drive missing in the installer | Installer booted in legacy mode. Boot the USB stick's `UEFI:` entry. |
| No `Windows Boot Manager` after install | CSM still enabled, or driver inserted in the wrong volume |
| Flashback light blinks then stops, nothing changes | Wrong file name, the stick isn't FAT32, or you used a USB port that isn't the Flashback port |
| Volume too full to insert | Free space by removing unused option ROMs (only modules you know you don't need) |
