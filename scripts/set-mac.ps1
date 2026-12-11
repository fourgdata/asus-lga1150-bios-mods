<#
.SYNOPSIS
  Writes a MAC address into the Intel GbE region of a raw image and fixes the GbE checksum.
  Use it when rebuilding a BIOS from a vendor image (see docs/recovery.md).

.DESCRIPTION
  The GbE region on 8/9-series boards holds the onboard Intel LAN's NVM. The MAC is stored in
  the first 6 bytes (words 0x00-0x02), and words 0x00-0x3F must add up to 0xBABA (the checksum
  word is 0x3F). The region often holds two copies (banks) of the NVM. This script updates every
  bank that already has a valid checksum and leaves invalid banks alone.

  The input is never modified; the result is written to -OutFile.

.EXAMPLE
  .\set-mac.ps1 -Path rebuilt.bin -Mac 10:BF:48:12:34:56 -OutFile rebuilt-mac.bin
#>
param(
  [Parameter(Mandatory)][string]$Path,
  [Parameter(Mandatory)][string]$Mac,
  [Parameter(Mandatory)][string]$OutFile
)
$ErrorActionPreference = 'Stop'

$macBytes = [byte[]]($Mac -split '[:-]' | ForEach-Object { [Convert]::ToByte($_, 16) })
if ($macBytes.Length -ne 6) { throw "MAC must be 6 bytes, like 10:BF:48:12:34:56" }
if ($macBytes[0] -band 1) { throw "That's a multicast MAC (first byte is odd). Use the MAC from your board's sticker." }

$b = [IO.File]::ReadAllBytes((Resolve-Path $Path))
if (($b.Length % 1MB) -ne 0) { throw "Use a raw image (.bin). Convert a .CAP with cap-to-bin.ps1 first." }
if ([BitConverter]::ToUInt32($b, 0x10) -ne 0x0FF0A55A) { throw "No Intel flash descriptor found. Is this a full chip image?" }

# find the GbE region from the descriptor
$frba  = (([BitConverter]::ToUInt32($b, 0x14) -shr 16) -band 0xFF) -shl 4
$flreg = [BitConverter]::ToUInt32($b, $frba + 4*3)
$base  = ($flreg -band 0x7FFF) -shl 12
$limit = ((($flreg -shr 16) -band 0x7FFF) -shl 12) -bor 0xFFF
if ($limit -le $base -or $base -eq 0) { throw "This image has no GbE region (board without Intel LAN?)." }

function Get-Sum([int]$bank) { $s = 0; for ($w = 0; $w -lt 0x40; $w++) { $s += [BitConverter]::ToUInt16($b, $bank + 2*$w) }; $s -band 0xFFFF }

$banks = @()
for ($bank = $base; $bank -lt $limit; $bank += 0x1000) { if ((Get-Sum $bank) -eq 0xBABA) { $banks += $bank } }
if (-not $banks) { throw "No GbE bank with a valid checksum found. The GbE region may be corrupt; copy it from your own dump instead." }

foreach ($bank in $banks) {
  $old = ($b[$bank..($bank+5)] | ForEach-Object { '{0:X2}' -f $_ }) -join ':'
  [Array]::Copy($macBytes, 0, $b, $bank, 6)
  $sumWithout = 0; for ($w = 0; $w -lt 0x3F; $w++) { $sumWithout += [BitConverter]::ToUInt16($b, $bank + 2*$w) }
  $chk = (0xBABA - $sumWithout) -band 0xFFFF
  [Array]::Copy([BitConverter]::GetBytes([uint16]$chk), 0, $b, $bank + 0x7E, 2)
  Write-Host ("Bank at 0x{0:X6}: {1} -> {2}, checksum 0x{3:X4}" -f $bank, $old, (($macBytes | ForEach-Object { '{0:X2}' -f $_ }) -join ':'), $chk)
  if ((Get-Sum $bank) -ne 0xBABA) { throw "Checksum check failed after writing. Nothing was saved." }
}

[IO.File]::WriteAllBytes($OutFile, $b)
Write-Host "Saved $OutFile. Run check-image.ps1 on it before flashing." -ForegroundColor Green
