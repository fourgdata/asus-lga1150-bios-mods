# Auto-binning: the board bins the CPU by itself

[binning.md](binning.md) shows how to bin a damaged CPU by hand. **AutoBin** makes the board do it on its own. It's a small UEFI driver you add to the BIOS. On every boot it tests each core, and if one is bad, it switches it off and reboots once. Nothing on the CPU is changed; it only uses the same BIOS settings you'd set by hand.

> **⚠️ Untested.** The C code in [firmware/AutoBinPkg](../firmware/AutoBinPkg) has **not been compiled or run** yet, on any machine. The PowerShell helpers around it are tested (`tests\run-tests.ps1`). Expect build errors and bugs on the first try. Start in report mode, from a USB stick, with a CH341A ready.

## What it does on each boot

```
power on ─► BIOS starts all cores ─► AutoBin runs (DXE phase)
                                       │
                                       ├─ 1. list every core and thread (UEFI MP services)
                                       ├─ 2. run the same test on each one, with a time limit
                                       ├─ 3. compare each result with core 0's
                                       ├─ 4. choose: how many cores, Hyper-Threading on/off
                                       └─ 5. report mode: save the result
                                             apply mode:  write Setup, save the result, reboot once
```

**The test** is integer and memory work: xorshift random numbers, 64-bit multiplies and divides, rotates, and read-modify-write over a 4 KB buffer, 2 million rounds (`-LongTest`: 32 million). Every core has to produce the same checksum as core 0. A core is marked bad if it:

- failed its built-in self-test (the firmware reports this),
- doesn't finish within the time limit (1 s by default): it hung,
- gives a different checksum: wrong math or memory,
- reports the wrong APIC ID: it's confused about which core it is.

## How it chooses

Haswell's BIOS can only do two things: run **fewer cores**, switched off from the highest one down, and turn **Hyper-Threading** off for all cores at once. So AutoBin compares two options and keeps the one with more working threads. On a tie it keeps more physical cores.

Examples on a 4-core, 8-thread CPU (i7-4770):

| What's broken | HT on: keep cores below the first bad one | HT off: keep cores below the first bad **thread 0** | AutoBin picks |
|---|---|---|---|
| nothing | | | no change |
| core 3, thread 0 hangs | 3 cores × 2 = 6 threads | 3 cores = 3 threads | **3 cores, HT on** |
| core 1, thread 0 wrong | 1 core × 2 = 2 | 1 core = 1 | **1 core, HT on** |
| core 2, thread 1 wrong | 2 cores × 2 = 4 | 4 cores = 4 | **4 cores, HT off** (tie, more real cores) |
| core 0, thread 1 wrong | not possible (0 cores) | 4 cores = 4 | **4 cores, HT off** |

It **never switches anything back on** by itself. To undo it, change the settings in the BIOS menu, or clear CMOS.

**Loop protection:** after 2 binning reboots in a row that didn't fix the problem, AutoBin stops changing settings and only reports. The count resets after a boot where every core passes.

## What it can't do

- **The board hangs before AutoBin runs.** If a dead core freezes the board early in boot, before the DXE phase, the driver never runs. Use the manual way: edit the settings with a CH341A ([binning.md](binning.md)).
- **Core 0 is dead.** Everything, including AutoBin, runs on core 0.
- **Switch off one specific core.** Only "the first N cores" is possible. If core 1 is bad, you're left with 1 core.
- **Find faults that only appear under heavy load or heat.** A boot test may miss them. Use `-LongTest`, and use Windows stress tests to confirm.
- **Fix anything outside the cores:** memory controller, ring bus, cache shared by all cores, iGPU.

## Step 1: Build it

You need [EDK2](https://github.com/tianocore/edk2) (tag `edk2-stable202405`), on Linux or WSL:

```bash
git clone -b edk2-stable202405 --recursive https://github.com/tianocore/edk2.git
cd edk2 && make -C BaseTools && . edksetup.sh
export PACKAGES_PATH=$PWD:/path/to/asus-lga1150-bios-mods/firmware
build -p AutoBinPkg/AutoBinPkg.dsc -a X64 -t GCC5 -b RELEASE
```

You get `AutoBinDxe.efi` (for the BIOS) and `AutoBinApp.efi` (for a USB stick) under `Build/AutoBinPkg/RELEASE_GCC5/X64/`.

## Step 2: Find your board's two Setup offsets

AutoBin writes two bytes in the BIOS `Setup` variable. Their position is different on every board and BIOS version.

1. Extract the **Setup** module from your BIOS with UEFITool (search for the text "Active Processor Cores", then extract the PE32 body of the module that contains it).
2. Run [IFRExtractor-RS](https://github.com/LongSoft/IFRExtractor-RS) on it: `ifrextractor Setup.bin verbose`.
3. In the output, find these two lines and write down the `VarOffset` and the `VarStore` each one uses (it should be the one named `Setup`):
   - `OneOf Prompt: "Active Processor Cores"` ... `VarOffset: 0x...`
   - `OneOf Prompt: "Hyper-threading"` ... `VarOffset: 0x...`
4. Check the option values in the same block: usually "All" = 0, and HT Enabled = 1 / Disabled = 0. If yours differ, pass `-CoresAllValue`, `-HtEnabledValue` and `-HtDisabledValue`.

## Step 3: Try it from a USB stick first (report mode)

No BIOS mod needed for this:

```powershell
.\scripts\autobin-config.ps1 -Path AutoBinApp.efi -OutFile AutoBin.efi -CoresOffset 0x1A3 -HtOffset 0x1A5
```

(Your offsets will differ.) Copy `AutoBin.efi` to a FAT32 USB stick with a UEFI Shell (`EFI\BOOT\BOOTX64.EFI` = the Shell from the EDK2 releases), boot from it and run `AutoBin.efi`. It prints a table of every core and what it would set, and changes nothing.

To check the decision logic on a healthy CPU, pretend processors 2 and 3 failed:

```powershell
.\scripts\autobin-config.ps1 -Path AutoBinApp.efi -OutFile AutoBin-sim.efi -CoresOffset 0x1A3 -HtOffset 0x1A5 -SimulateFail 2,3
```

Never combine `-SimulateFail` with `-Apply`: that really switches cores off.

## Step 4: Put it in the BIOS

```powershell
.\scripts\autobin-config.ps1 -Path AutoBinDxe.efi -OutFile AutoBinDxe-board.efi -CoresOffset 0x1A3 -HtOffset 0x1A5
.\scripts\make-ffs.ps1       -Path AutoBinDxe-board.efi -OutFile AutoBinDxe.ffs
```

Insert `AutoBinDxe.ffs` the same way as the NVMe driver ([nvme-boot.md](nvme-boot.md)): after the last DXE driver in the volume that holds `CSMCORE`. Then check it's there and intact:

```powershell
.\scripts\fv-list.ps1 -Path modded.bin -Find 50D0008A-6471-478D-8F6A-C738EB665715
```

Flash it in **report mode first**. Boot into Windows and read what it found (admin PowerShell):

```powershell
.\scripts\autobin-log.ps1
```

If the report looks right, rebuild with `-Apply` and flash again. From then on the board bins the CPU on its own.

## Undo

- Flash the BIOS without the driver, or rebuild with `autobin-config.ps1 -Disable`.
- Cores AutoBin switched off stay off until you set "Active Processor Cores" back to All in the BIOS menu (or clear CMOS). With the driver still in apply mode, it will bin again on the next boot if a core still fails.

## Files

| File | What it is |
|---|---|
| `firmware/AutoBinPkg/AutoBin/AutoBin.c` | Test, decision, apply. Builds as both the driver and the app. |
| `firmware/AutoBinPkg/AutoBin/AutoBin.h` | Config block and log layout (shared with the scripts) |
| `firmware/AutoBinPkg/AutoBin/AutoBinDxe.inf` | DXE driver build, with its dependencies (MP services, variables) |
| `firmware/AutoBinPkg/AutoBin/AutoBinApp.inf` | UEFI Shell app build |
| `firmware/AutoBinPkg/AutoBinPkg.dsc`, `.dec` | EDK2 package |
| `scripts/autobin-config.ps1` | Shows or changes the built-in settings in the `.efi` |
| `scripts/make-ffs.ps1` | Wraps the `.efi` into an FFS file for UEFITool / MMTool |
| `scripts/autobin-log.ps1` | Reads AutoBin's last result from Windows |

## Sources

- UEFI PI spec vol. 2: `EFI_MP_SERVICES_PROTOCOL` (`GetProcessorInfo`, `StartupThisAP` with timeout, health status from BIST), DXE dependency expressions
- UEFI spec: variable services (`GetVariable`, `SetVariable`), `ResetSystem`
- Intel SDM vol. 3: CPUID leaf 1 (initial APIC ID)
- IFRExtractor-RS README (VarStore / VarOffset)
