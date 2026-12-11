<#
.SYNOPSIS
  Builds FAKE 8 MB test images for practising with the scripts. They contain no real
  firmware and must never be flashed.

  good.bin            valid descriptor + region map, MAC 10:BF:48:12:34:56
  good.CAP            good.bin behind a dummy 2048-byte capsule header
  bad-descriptor.bin  descriptor signature wiped (looks like a corrupted chip start)
  bad-mac.bin         GbE MAC set to the 88:88:88:88:87:88 placeholder
  blank.bin           all 0xFF (erased chip / failed read)

.EXAMPLE
  .\samples\make-samples.ps1
  .\scripts\check-image.ps1 -Path .\samples\bad-mac.bin
#>
param([string]$Dir = $PSScriptRoot)
$ErrorActionPreference = 'Stop'

$b = New-Object byte[] (8MB)
[Array]::Copy([BitConverter]::GetBytes([uint32]0x0FF0A55A), 0, $b, 0x10, 4)   # descriptor signature
[Array]::Copy([BitConverter]::GetBytes([uint32]0x00040003), 0, $b, 0x14, 4)   # FLMAP0: region table at 0x40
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

Save 'blank.bin' ([byte[]](,0xFF * 8MB))
