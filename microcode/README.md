# Intel microcode for LGA1150

Unmodified copies from Intel's official repo, [intel/Intel-Linux-Processor-Microcode-Data-Files](https://github.com/intel/Intel-Linux-Processor-Microcode-Data-Files) (`intel-ucode/`). They are redistributed under Intel's [license](license), which applies to these files only, not the MIT license of the rest of this repo.

| File | CPUID | CPUs | Revision | Date | SHA256 |
|---|---|---|---|---|---|
| `06-3c-03` | `306C3` | Haswell, Haswell Refresh, Devil's Canyon, Xeon E3 v3 | `0x28` | 2019-11-12 | `2af41bcbe3412aec07c720e2be6ebdd092adaf8a7635efef6c5480a0b53a185d` |
| `06-47-01` | `40671` | Broadwell desktop (i5-5675C, i7-5775C), Xeon E3 v4 | `0x22` | 2019-11-12 | `dce369d38787c633fa96050c668be7295852f1ec730863bdecfaf25b0e30d6e6` |

These were the newest revisions in Intel's repo when this was added (December 2026). Intel has stopped updating these CPUs, so these are most likely the final versions.

## Using them

See [docs/microcode.md](../docs/microcode.md). In short: UBU can insert them for you, or you can add them by hand in UEFITool. Each file is one raw microcode update and starts with the standard 48-byte Intel header.

Check a file before using it:

```powershell
Get-FileHash .\microcode\06-3c-03 -Algorithm SHA256
```
