# Sample test images

`test-images.zip` contains **fake** 8 MB images for practising with the scripts. They contain no real firmware. **Never flash them.**

| File | What's wrong with it | `check-image.ps1` result |
|---|---|---|
| `good.bin` | Nothing: valid descriptor, regions and MAC | passes |
| `good.CAP` | Same image behind a 2048-byte capsule header | passes, detected as `.CAP` |
| `bad-descriptor.bin` | Descriptor signature wiped | fails: no descriptor |
| `bad-mac.bin` | MAC set to the `88:88:88:88:87:88` placeholder | fails: placeholder MAC |
| `blank.bin` | All `0xFF`, like an erased chip | fails: no descriptor, mostly blank |

Try it:

```powershell
Expand-Archive .\samples\test-images.zip .\samples\test
.\scripts\check-image.ps1 -Path .\samples\test\bad-mac.bin
.\scripts\cap-to-bin.ps1  -Path .\samples\test\good.CAP
```

To regenerate them: `.\samples\make-samples.ps1 -Dir .\samples\test`
