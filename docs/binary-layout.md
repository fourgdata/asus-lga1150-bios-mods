# Inside the SPI chip: a byte-level map

How an 8 MB Asus 8/9-series image is laid out, down to the bytes the scripts read. Offsets are from the start of the raw image (add 0x800 for a `.CAP`). All numbers are little-endian: `5A A5 F0 0F` in a hex editor is the dword `0x0FF0A55A`.

## The whole chip

```
0x000000 ┌──────────────────────────┐
         │ Flash descriptor   4 KB  │  region map, access rights, straps
0x001000 ├──────────────────────────┤
         │ GbE                8 KB  │  Intel LAN NVM, two 4 KB banks, MAC at the start
0x003000 ├──────────────────────────┤
         │ Intel ME        ~2 MB    │  ME 9.x firmware (1.5 MB or 5 MB SKU)
0x200000 ├──────────────────────────┤
         │ BIOS               6 MB  │  UEFI firmware volumes (Aptio IV)
         │   ├ NVRAM volume         │  setup settings, boot order
         │   ├ main volume          │  PEI modules, microcode file
         │   └ compressed DXE volume│  drivers, CSM, setup UI (LZMA)
0x7FFFFF └──────────────────────────┘
```

Exact region bounds differ per board. `descriptor-info.ps1` prints yours.

## Flash descriptor (IFD v1)

```
Offset  Size  Name      Meaning
0x000   16    reserved  often FF... (newer PCHs put the signature at 0x000 instead)
0x010   4     FLVALSIG  0x0FF0A55A, "this chip has a descriptor"
0x014   4     FLMAP0    bits 7:0 FCBA, 9:8 NC, 23:16 FRBA, 26:24 NR
0x018   4     FLMAP1    bits 7:0 FMBA, 10:8 NM, 23:16 FISBA, 31:24 ISL
0x01C   4     FLMAP2    bits 7:0 FMSBA, 15:8 MSL
```

The `*BA` fields are pointers with the low 4 bits cut off: FRBA `0x04` means the region table is at `0x04 << 4 = 0x040`. `NR`, `NC` and `NM` count from 0 (NR = 4 → 5 regions).

**Region entry (FLREG), 4 bytes each, at FRBA:**

```
 31      30:16        15     14:0
┌───┬───────────────┬───┬──────────────┐
│ 0 │ limit >> 12   │ 0 │ base >> 12   │
└───┴───────────────┴───┴──────────────┘
```

Example: `0x07FF0200` → base `0x200 << 12 = 0x200000`, limit `(0x7FF << 12) | 0xFFF = 0x7FFFFF`. That's the BIOS region. An unused region has base > limit, such as `0x00007FFF`.

**Master entry (FLMSTR), 4 bytes each, at FMBA:**

```
 31:24        23:16        15:0
┌────────────┬────────────┬──────────────┐
│ write mask │ read mask  │ requester ID │
└────────────┴────────────┴──────────────┘
mask bit:  0 = descriptor  1 = BIOS  2 = ME  3 = GbE  4 = PDR
```

Retail Asus boards ship `0x0A0B0000` for the CPU: read `0x0B` (descriptor, BIOS, GbE), write `0x0A` (BIOS, GbE). Bit 2 is clear in the write mask, so Windows tools can't touch the ME region. That's why ME repairs need a CH341A. `descriptor-info.ps1` reports this as "Descriptor LOCKED".

## GbE region

```
Word   Bytes   Meaning
0x00   0-5     MAC address (bytes in order, 10 BF 48 12 34 56 = 10:BF:48:12:34:56)
...
0x3F   7E-7F   checksum: words 0x00..0x3F add up to 0xBABA
```

Change the MAC without fixing word 0x3F and the LAN controller rejects the whole bank. `set-mac.ps1` recalculates it.

## UEFI firmware volume

```
Offset  Size  Field
0x00    16    zero vector
0x10    16    file system GUID   8C8CE578-... = FFS v2
0x20    8     volume length
0x28    4     "_FVH"             what the scripts search for
0x2C    4     attributes         bit 11 = erase polarity (erased flash reads as FF)
0x30    2     header length
0x32    2     checksum           all header words add up to 0x0000
0x34    2     ext header offset
0x37    1     revision (2)
0x38    8*n   block map, ends with {0, 0}
```

Files start right after the header, each on an 8-byte boundary.

## FFS file

```
Offset  Size  Field
0x00    16    file GUID          what UEFITool shows; NvmExpressDxe = 5BE3BDF4-...
0x10    1     header checksum    header bytes add up to 0 (counting 0x11 and 0x17 as 0)
0x11    1     data checksum      data + this byte add up to 0, or 0xAA if not used
0x12    1     type               01 RAW, 07 DRIVER, 0B FV_IMAGE ...
0x13    1     attributes         0x40 = data checksum in use
0x14    3     size               header + data, 24-bit
0x17    1     state              F8 = valid (bits inverted because of erase polarity)
0x18    ...   sections
```

**Section header**, 4 bytes, on 4-byte boundaries: 3-byte size + 1-byte type. Type `0x10` is the PE32 driver code, and `0x15` is the name in UTF-16 (that's where `fv-list.ps1` gets "NvmExpressDxe"). Type `0x02` with the LZMA GUID `EE4E5898-...` holds the compressed DXE volume.

Why the checksums matter: if you hand-edit one byte inside a driver, the data checksum no longer adds up. Aptio then refuses the file, or the board won't post. `samples/bad-fv.bin` shows this: one bit flipped, and `fv-list.ps1` reports `Data BAD`.

## Microcode update

```
Offset  Size  Field
0x00    4     header version (1)
0x04    4     update revision      e.g. 0x28
0x08    4     date, BCD            0x11122019 = 2019-11-12
0x0C    4     CPUID                0x000306C3 = Haswell
0x10    4     checksum             all dwords of the update add up to 0
0x14    4     loader revision (1)
0x18    4     platform flags       which CPU packages it applies to
0x1C    4     data size
0x20    4     total size
0x30    ...   encrypted update data
```

On Aptio IV all microcode updates sit back to back inside one RAW FFS file with GUID `17088572-...`. `microcode-info.ps1` finds each one by its header and checks the dword sum.

## Try it

```powershell
.\samples\make-samples.ps1 -Dir .\samples\test
.\scripts\descriptor-info.ps1 -Path .\samples\test\good.bin
.\scripts\fv-list.ps1 -Path .\samples\test\good.bin
.\scripts\fv-list.ps1 -Path .\samples\test\bad-fv.bin
.\scripts\microcode-info.ps1 -Path .\samples\test\good.bin
```

Then open `good.bin` in a hex editor (HxD is free) and find each structure at the offsets above.

## Sources

- Intel 8-series / 9-series PCH datasheets, SPI chapter (descriptor, FLREG, FLMSTR)
- coreboot `util/ifdtool` (field positions for IFD v1)
- UEFI Platform Initialization spec, vol. 3 (firmware volumes, FFS, sections)
- Intel SDM vol. 3, "Microcode Update Facilities"
- Intel I217/I218 datasheets (GbE NVM checksum)
