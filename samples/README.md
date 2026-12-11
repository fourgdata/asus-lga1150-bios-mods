# Sample test images

`test-images.zip` contains **fake** 8 MB images for practising with the scripts. They contain no real firmware. **Never flash them.**

| File | What's wrong with it | `check-image.ps1` result |
|---|---|---|
| `good.bin` | Nothing: full descriptor, regions, MAC, and a UEFI volume with a fake NVMe driver and real microcode | passes |
| `good.CAP` | Same image behind a 2048-byte capsule header | passes, detected as `.CAP` |
| `bad-descriptor.bin` | Descriptor signature wiped | fails: no descriptor |
| `bad-mac.bin` | MAC set to the `88:88:88:88:87:88` placeholder | fails: placeholder MAC |
| `bad-fv.bin` | One bit flipped inside the fake NVMe driver | passes `check-image`, but `fv-list.ps1` reports `Data BAD` |
| `blank.bin` | All `0xFF`, like an erased chip | fails: no descriptor, mostly blank |

Try it:

```powershell
Expand-Archive .\samples\test-images.zip .\samples\test
.\scripts\check-image.ps1 -Path .\samples\test\bad-mac.bin
.\scripts\cap-to-bin.ps1  -Path .\samples\test\good.CAP
```

To regenerate them: `.\samples\make-samples.ps1 -Dir .\samples\test`

Then try the binary tools on them:

```powershell
.\scripts\descriptor-info.ps1 -Path .\samples\test\good.bin
.\scripts\fv-list.ps1        -Path .\samples\test\bad-fv.bin
.\scripts\microcode-info.ps1 -Path .\samples\test\good.bin
```

See [docs/binary-layout.md](../docs/binary-layout.md) for what each structure means.
