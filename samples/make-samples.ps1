<#
.SYNOPSIS
  Builds FAKE 8 MB test images for practising with the scripts. They contain no real
  firmware and must never be flashed.

  good.bin            full descriptor (SPI settings, locked access table, straps, VSCC), MAC
                      10:BF:48:12:34:56, and a UEFI volume at 0x210000 holding a fake
                      NvmExpressDxe driver and the real 306C3 microcode file
  good.CAP            good.bin behind a dummy 2048-byte capsule header
  bad-descriptor.bin  descriptor signature wiped (looks like a corrupted chip start)
  bad-mac.bin         GbE MAC set to the 88:88:88:88:87:88 placeholder
  bad-fv.bin          one bit flipped inside the fake NVMe driver (data checksum fails)
  blank.bin           all 0xFF (erased chip / failed read)

.EXAMPLE
  .\samples\make-samples.ps1
  .\scripts\check-image.ps1 -Path .\samples\bad-mac.bin
#>
param([string]$Dir = $PSScriptRoot)
$ErrorActionPreference = 'Stop'

$b = New-Object byte[] (8MB)
[Array]::Copy([BitConverter]::GetBytes([uint32]0x0FF0A55A), 0, $b, 0x10, 4)   # descriptor signature
function Set-Dword([byte[]]$img, [int]$o, [long]$v) { [Array]::Copy([BitConverter]::GetBytes([uint32]$v), 0, $img, $o, 4) }
Set-Dword $b 0x14 0x04040003   # FLMAP0: component table 0x30, 1 chip, region table 0x40, 5 regions
Set-Dword $b 0x18 0x12100206   # FLMAP1: master table 0x60, 3 masters, PCH straps 0x100, 18 straps
Set-Dword $b 0x1C 0x00000120   # FLMAP2: processor straps 0x200, 1 strap
Set-Dword $b 0x30 0x24900004   # FLCOMP: 8 MB, read 20 MHz, fast read 50 MHz, write/erase 50 MHz
Set-Dword $b 0x60 0x0A0B0000   # FLMSTR1 CPU: read desc/BIOS/GbE, write BIOS/GbE (locked)
Set-Dword $b 0x64 0x0C0D0000   # FLMSTR2 ME:  read desc/ME/GbE,   write ME/GbE
Set-Dword $b 0x68 0x08080118   # FLMSTR3 GbE: read/write GbE
for ($i = 0; $i -lt 18; $i++) { Set-Dword $b (0x100 + 4*$i) (0x11110000 * ($i % 3) + $i) }   # fake strap values
Set-Dword $b 0xEFC 0x000002EE  # FLUMAP1: VSCC table at 0xEE0, 2 dwords
Set-Dword $b 0xEE0 0x001740EF  # JEDEC ID EF 40 17 (Winbond W25Q64)
Set-Dword $b 0xEE4 0x20052005  # VSCC: 4 KB erase, 64-byte write
function Set-Region($i, $base, $limit) {
  $v = [uint32](($limit -shl 16) -bor $base)
  [Array]::Copy([BitConverter]::GetBytes($v), 0, $b, 0x40 + 4*$i, 4)
}
Set-Region 0 0x000 0x000      # Descriptor 0x000000-0x000FFF
Set-Region 1 0x200 0x7FF      # BIOS       0x200000-0x7FFFFF
Set-Region 2 0x003 0x1FF      # ME         0x003000-0x1FFFFF
Set-Region 3 0x001 0x002      # GbE        0x001000-0x002FFF
Set-Region 4 0x7FFF 0x000     # PDR unused (base > limit)
[Array]::Copy([byte[]](0x10,0xBF,0x48,0x12,0x34,0x56), 0, $b, 0x1000, 6)
function Set-GbeChecksum([byte[]]$img, [int]$bank) {   # words 0x00-0x3F must add up to 0xBABA
  $s = 0; for ($w = 0; $w -lt 0x3F; $w++) { $s += [BitConverter]::ToUInt16($img, $bank + 2*$w) }
  [Array]::Copy([BitConverter]::GetBytes([uint16]((0xBABA - $s) -band 0xFFFF)), 0, $img, $bank + 0x7E, 2)
}
Set-GbeChecksum $b 0x1000
$ff = [byte[]](,0xFF * 0x200000); [Array]::Copy($ff, 0, $b, 0x400000, $ff.Length)   # some free space
$tag = [Text.Encoding]::ASCII.GetBytes('FAKE TEST IMAGE - DO NOT FLASH'); [Array]::Copy($tag, 0, $b, 0x200000, $tag.Length)

# --- a small UEFI firmware volume (UEFI PI spec vol. 3) at 0x210000 in the BIOS region ---
function Sum8([byte[]]$a, [int]$o, [int]$n) { $s = 0; for ($i = 0; $i -lt $n; $i++) { $s += $a[$o + $i] }; $s -band 0xFF }
function New-Section([int]$type, [byte[]]$data) {
  $s = New-Object byte[] (4 + $data.Length)
  $n = $s.Length; $s[0] = $n -band 0xFF; $s[1] = ($n -shr 8) -band 0xFF; $s[2] = ($n -shr 16) -band 0xFF; $s[3] = $type
  [Array]::Copy($data, 0, $s, 4, $data.Length); , $s
}
function New-Ffs([string]$guid, [int]$type, [byte[]]$data, [bool]$checksum) {
  $f = New-Object byte[] (0x18 + $data.Length)
  [Array]::Copy([Guid]::Parse($guid).ToByteArray(), 0, $f, 0, 16)
  $n = $f.Length; $f[0x14] = $n -band 0xFF; $f[0x15] = ($n -shr 8) -band 0xFF; $f[0x16] = ($n -shr 16) -band 0xFF
  $f[0x12] = $type; $f[0x13] = $(if ($checksum) { 0x40 } else { 0 })
  $f[0x10] = (0x100 - (Sum8 $f 0 0x18)) -band 0xFF                     # header checksum (File and State still 0)
  [Array]::Copy($data, 0, $f, 0x18, $data.Length)
  $f[0x11] = $(if ($checksum) { (0x100 - (Sum8 $f 0x18 $data.Length)) -band 0xFF } else { 0xAA })
  $f[0x17] = 0xF8                                                       # state: header + data valid, inverted (erase polarity 1)
  , $f
}
$fvBase = 0x210000; $fvLen = 0x20000
$fv = [byte[]](,0xFF * $fvLen)
[Array]::Clear($fv, 0, 0x10)                                                         # zero vector
[Array]::Copy([Guid]::Parse('8C8CE578-8A3D-4F1C-9935-896185C32DD3').ToByteArray(), 0, $fv, 0x10, 16)   # FFS v2
[Array]::Copy([BitConverter]::GetBytes([uint64]$fvLen), 0, $fv, 0x20, 8)
[Array]::Copy([Text.Encoding]::ASCII.GetBytes('_FVH'), 0, $fv, 0x28, 4)
Set-Dword $fv 0x2C 0x0004FEFF                                                        # attributes, erase polarity 1
$fv[0x30] = 0x48; $fv[0x31] = 0; $fv[0x32] = 0; $fv[0x33] = 0; $fv[0x34] = 0; $fv[0x35] = 0; $fv[0x36] = 0; $fv[0x37] = 2
Set-Dword $fv 0x38 ($fvLen / 0x1000); Set-Dword $fv 0x3C 0x1000; Set-Dword $fv 0x40 0; Set-Dword $fv 0x44 0   # block map
$hs = 0; for ($i = 0; $i -lt 0x48; $i += 2) { $hs += [BitConverter]::ToUInt16($fv, $i) }
[Array]::Copy([BitConverter]::GetBytes([uint16]((0x10000 - ($hs -band 0xFFFF)) -band 0xFFFF)), 0, $fv, 0x32, 2)

$pe = New-Object byte[] 0x200; $pe[0] = 0x4D; $pe[1] = 0x5A                            # 'MZ', a fake PE32 body
$mark = [Text.Encoding]::ASCII.GetBytes('FAKE DRIVER'); [Array]::Copy($mark, 0, $pe, 0x40, $mark.Length)
$ui = [Text.Encoding]::Unicode.GetBytes("NvmExpressDxe`0")
$sec1 = New-Section 0x10 $pe; $sec2 = New-Section 0x15 $ui
$pad = (4 - ($sec1.Length % 4)) % 4
$nvme = New-Ffs '5BE3BDF4-53CF-46A3-A6A9-73C34A6E5EE3' 0x07 ([byte[]]($sec1 + (New-Object byte[] $pad) + $sec2)) $true
$ucodePath = Join-Path $PSScriptRoot '..\microcode\06-3c-03'
$ucode = New-Ffs '17088572-377F-44EF-8F4E-B09FFF46A070' 0x01 ([IO.File]::ReadAllBytes($ucodePath)) $false
$o = 0x48
foreach ($file in @(, $nvme) + @(, $ucode)) { [Array]::Copy($file, 0, $fv, $o, $file.Length); $o = ($o + $file.Length + 7) -band -8 }
[Array]::Copy($fv, 0, $b, $fvBase, $fvLen)
$nvmeData = $fvBase + 0x48 + 0x18 + 4 + 0x40                                          # inside the fake driver body

function Save($name, [byte[]]$data) { [IO.File]::WriteAllBytes((Join-Path $Dir $name), $data); Write-Host "  $name" }
Write-Host "Writing fake test images to $Dir"
Save 'good.bin' $b

$hdr = New-Object byte[] 0x800
Save 'good.CAP' ([byte[]]($hdr + $b))

$x = [byte[]]$b.Clone(); $x[0x10] = 0xFF; $x[0x11] = 0xFF
Save 'bad-descriptor.bin' $x

$x = [byte[]]$b.Clone(); [Array]::Copy([byte[]](0x88,0x88,0x88,0x88,0x87,0x88), 0, $x, 0x1000, 6)
Set-GbeChecksum $x 0x1000
Save 'bad-mac.bin' $x

$x = [byte[]]$b.Clone(); $x[$nvmeData] = $x[$nvmeData] -bxor 0x01
Save 'bad-fv.bin' $x

Save 'blank.bin' ([byte[]](,0xFF * 8MB))
