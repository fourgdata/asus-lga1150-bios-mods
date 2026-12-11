# Recovery: rebuilding a dead or corrupt BIOS

Signs of a corrupt BIOS: no POST, a boot loop, Q-code stuck early, "BIOS checksum error", or a LAN port that lost its MAC (shows `88:88:88:88:87:88` or is missing).

## What you need

- CH341A programmer with a SOIC8 clip (or a spare chip if yours is socketed)
- Software to read and write the chip: NeoProgrammer, or [flashrom](https://www.flashrom.org/)
- The latest stock `.CAP` for your exact board
- UEFITool 0.28.0 and a hex editor (HxD)

## 1. Dump what's there

Even a corrupt chip usually still has your board's identity on it.

1. **Power off and unplug the PSU.** Remove the CMOS battery.
2. Clip the chip (pin 1 = dot) and read it **twice**.
3. Compare the hashes. If they differ, reseat the clip and read again.

```powershell
Get-FileHash .\dump1.bin, .\dump2.bin -Algorithm SHA256
```

## 2. Work out what's broken

Open the dump in UEFITool and run `scripts/check-image.ps1` on it:

| Check | Bad sign |
|---|---|
| Size | Not exactly 8 MB, so a bad read |
| Descriptor signature at `0x10` | Missing, so the start of the chip is erased or garbage |
| UEFITool parse | Volumes it can't parse, or checksum errors in the BIOS region |
| Whole regions full of `FF` | Erased by a failed flash |

## 3. Rebuild

1. Convert the stock image: `scripts/cap-to-bin.ps1 -Path Z97A-XXXX.CAP` gives a clean 8 MB `.bin`.
2. **Bring your identity over from the dump:**
   - **MAC address:** copy the GbE region (or just the first 6 bytes of it) from your dump into the clean image at the same offset. If you only have the MAC (from the sticker on the LAN port or the box), run `scripts/set-mac.ps1`: it writes the MAC and fixes the GbE checksum.
   - **Serial, UUID and DMI:** these live in NVRAM/SMBIOS data in the BIOS region. If your dump's NVRAM still parses, use AMIDEWIN afterwards to write the serial and UUID back from Windows:
     `amidewin64 /SS "<serial>"`, `amidewin64 /SU "<uuid>"`
3. Leave the **ME region** stock unless you know the dump's ME is healthy. A corrupt ME can cause a 30-minute shutdown or a no-POST.
4. Check the rebuilt image: `scripts/check-image.ps1 -Path rebuilt.bin`.

## 4. Flash and verify

1. Erase, write, then **verify** in your programmer software.
2. Remove the clip, put the CMOS battery back and boot.
3. Load optimized defaults in BIOS on first boot.

## Notes

- Never flash a dump from a different board. Even the same model has different MAC addresses and serials.
- If the board POSTs but the LAN is dead, the GbE region is the first thing to check.
