# Troubleshooting

Find the symptom, then follow the link. Before any fix, make two dumps of the chip and compare them (`ch341a.ps1 read`).

## After flashing

| Symptom | Likely cause | What to try |
|---|---|---|
| No POST, no beep, Q-LED stuck on CPU or DRAM | BIOS region corrupt or wrong board image | Reflash your own backup with a CH341A ([ch341a.md](ch341a.md)) |
| Powers on for 1-2 seconds, then off, in a loop | Corrupt ME region | Replace ME region from stock BIOS ([intel-me.md](intel-me.md)) |
| Boots, but shuts down after ~30 minutes | ME not running | Same as above |
| Onboard LAN gone, or MAC is `88:88:88:88:87:88` | GbE region from the vendor image, not your board | `set-mac.ps1` with the MAC from the sticker ([recovery.md](recovery.md)) |
| Windows activation lost, serial shows "System Serial Number" | DMI data not copied | AMIDEWIN, see [recovery.md](recovery.md) |
| EZ Flash says "not a proper BIOS" | Modded image, signature check | Use Flashback or CH341A ([compatibility.md](compatibility.md)) |
| Flashback light blinks then stays on | Wrong file name, USB stick format, or a stick Flashback doesn't like | FAT32 stick, file renamed with BIOS Renamer, Flashback USB port. If it still fails, **try another stick**: small USB 2.0 sticks work best ([basics.md](basics.md#usb-bios-flashback-step-by-step)) |
| AFU refuses the modded file ("secure flash" error) | Capsule still on, or wrong AFU version | Strip the capsule (`cap-to-bin.ps1`), use AFU 3.05.04 with `/GAN` ([basics.md](basics.md#afu-with-gan-boards-without-flashback)) |
| XMP / RAM overclock won't stick after a mod | Reported on a modded Maximus VI Hero BIOS | Rebuild the mod from the stock BIOS with only the NVMe file added |

## NVMe

| Symptom | What to try |
|---|---|
| Drive missing in boot menu | CSM off, OS type "Other OS", install Windows in UEFI mode. Check the driver went into the right volume ([nvme-boot.md](nvme-boot.md)). |
| Drive shows, boot fails | Windows was installed in legacy mode. Reinstall in UEFI mode or convert with `mbr2gpt`. |
| Slow speeds | Adapter in a chipset PCIe slot (x2 / PCIe 2.0). Use a CPU slot (top x16). |

## Microcode

| Symptom | What to try |
|---|---|
| Revision unchanged in Windows | Windows may load its own microcode. Check with `microcode-info.ps1` that the BIOS file holds the new one. |
| Broadwell CPU doesn't boot | Needs a 9-series board with Broadwell support in the BIOS. Microcode alone isn't enough. |
| `microcode-info.ps1` says BAD | That copy is corrupt. Re-insert from `microcode/`. |

## CH341A

| Symptom | What to try |
|---|---|
| Chip not detected | Reseat the clip, pin 1 matches the dot. Unplug the board's PSU. Try a different chip name with `-Chip`. |
| Two reads differ | Bad contact. Reseat and read again until two match. |
| Verify fails after write | Erase is automatic in flashrom; reseat and write again. If it keeps failing, the chip may be worn; replace it (same model). |
