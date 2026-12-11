# Binning: running a damaged CPU on its working cores

## Why "binning"

Chip makers test every CPU that comes off the wafer and sort ("bin") them by what works. Parts that fail or don't make the cut get switched off, and the chip is sold as a lower model.

The CPUs these boards run are a good example: a Haswell **Core i5** quad-core is the same die as a **Core i7**, with Hyper-Threading and part of the L3 cache switched off at the factory. Many dual-core Pentiums and Celerons are cut down further.

(GPU makers do the same: lower cards are often the same die as higher ones, with some shader units turned off.)

This mod does the same thing after the fact, for a CPU that got damaged later. You "bin" it yourself: switch off the bad core or the second thread of each core, and keep using it as a lower-tier part.

| | Factory binning | This mod |
|---|---|---|
| Who does it | Chip maker, before sale | You, in the BIOS |
| How units are turned off | Permanent fuses on the die | BIOS settings, applied at every boot |
| Reversible | No | Yes: set the options back, or clear CMOS |
| Which units | Any defective ones | Only what the BIOS offers: a core count and Hyper-Threading |

This page is the manual way. To have the board test the cores and bin the CPU by itself at every boot, see [auto-binning.md](auto-binning.md) (untested code).

## How it works

A CPU with a damaged core often won't POST, or it crashes under load. On Haswell and Broadwell the firmware can tell the CPU to bring up fewer cores, or to turn off Hyper-Threading, before the OS starts. If the dead part is one the firmware leaves off, the system boots on the cores that still work.

> This only helps when the damage is limited to individual cores or threads. A broken memory controller, ring bus or iGPU can't be bypassed this way.

## The settings involved

On Aptio IV these live in the **Setup** variable:

| Setting | Effect |
|---|---|
| `Active Processor Cores` | All / 1 / 2 / 3: how many cores to enable |
| `Hyper-threading` | Enabled / Disabled |

Asus shows these under **Advanced > CPU Configuration** on many boards. If yours does, just change them there.

## When the option is hidden or the board won't POST

### 1. Find the variable offsets

1. Open the stock BIOS in UEFITool and search for the text `Active Processor Cores`.
2. Extract the **body** of the module that contains it (the Setup module).
3. Run IFRExtractor-RS on it: `ifrextractor setup.bin verbose`.
4. In the output, find the `OneOf` for `Active Processor Cores` and note its `VarStore`, `VarOffset` and option values. Do the same for `Hyper-threading`.

Record what you find in your board's file in `boards/`. The offsets change between BIOS versions.

### 2. Set the value

**If the board still reaches the UEFI shell or GRUB:** boot a USB stick with a modified GRUB (`setup_var`) or RU.efi and write the value at the offset you found, for example:

```
setup_var 0x<VarOffset> 0x01
```

Then reboot.

**If the board won't POST at all:** with a CH341A, dump the chip, find the `Setup` NVRAM variable in UEFITool, change the byte at `VarOffset` with a hex editor, and write it back. Disabling HT is often enough, because the firmware then never starts the second thread of each core.

## Testing which core is dead

1. Start with `Active Processor Cores = 1` and `Hyper-threading = Disabled`.
2. If it boots, raise the core count one step at a time until it fails again.
3. Cores are enabled in a fixed order, so if core 3 is the dead one, "3 active cores" will boot and "All" won't. If core 0 is the dead one, this method can't save it.

## Undoing it

Load optimized defaults in the BIOS or clear CMOS. The Setup variable goes back to stock.
