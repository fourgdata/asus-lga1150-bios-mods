# Microcode updates

The CPU microcode in old Asus BIOS releases is often years out of date. Updating it brings newer errata and security fixes.

## CPUIDs on LGA1150

| CPUID | CPUs |
|---|---|
| `306C3` | Haswell, Haswell Refresh, Devil's Canyon (i3/i5/i7 4xxx), Pentium/Celeron, Xeon E3-1200 v3 |
| `40671` | Broadwell desktop (i5-5675C, i7-5775C, Xeon E3-1200 v4) |

Broadwell needs a **9-series** board (Z97/H97) and a BIOS that already supports it. Adding the microcode to an 8-series board won't make Broadwell work there.

## Option A: UBU (easiest)

UBU (UEFI BIOS Updater, from Win-Raid) handles Aptio IV images automatically.

1. Copy your stock `.CAP` into the UBU folder and run `UBU.bat`.
2. Choose the CPU microcode option and select the newest entries for `306C3` (and `40671` if you have a Z97/H97 board).
3. Exit and save. UBU writes `bios.bin`.
4. If you need a `.CAP` for Flashback, convert it back with [`scripts/bin-to-cap.ps1`](../scripts/bin-to-cap.ps1) using the original `.CAP` as the header source.

## Option B: UEFITool by hand

1. Use the files in [`microcode/`](../microcode/) (copied from Intel's official repo), or get newer ones from [intel/Intel-Linux-Processor-Microcode-Data-Files](https://github.com/intel/Intel-Linux-Processor-Microcode-Data-Files) if Intel ever releases any.
2. In UEFITool 0.28.0, find the microcode file. On Aptio IV this is the FFS file with GUID `17088572-377F-44EF-8F4E-B09FFF46A070`.
3. Extract it, rebuild it with the new microcode blobs, and use `Replace body...`. Keep the original alignment and size padding. If it no longer fits, use Option A.

## Checking it worked

Before flashing, check that the modded image holds the new microcode and that its checksum is OK:

```powershell
.\scripts\microcode-info.ps1 -Path modded.bin
```

After flashing:

- In Windows, HWiNFO shows the microcode revision on the CPU page.
- Or in PowerShell (Windows reports the revision in the registry):

```powershell
(Get-ItemProperty 'HKLM:\HARDWARE\DESCRIPTION\System\CentralProcessor\0').'Update Revision'
```

Compare it with the revision of the blob you inserted.
