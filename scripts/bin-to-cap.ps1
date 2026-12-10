<#
.SYNOPSIS
  Puts a raw/modded SPI image (.bin) back behind the capsule header taken from the
  original Asus .CAP, so it can be used with USB BIOS Flashback.

.NOTES
  The header is copied as-is. Flashback on these boards is reported not to check the
  signature, but EZ Flash does, so a modded .CAP will normally be rejected by EZ Flash.

.EXAMPLE
  .\bin-to-cap.ps1 -Bin bios-nvme.bin -OriginalCap Z97-A-ASUS-2801.CAP -OutFile Z97A.CAP
#>
param(
  [Parameter(Mandatory)][string]$Bin,
  [Parameter(Mandatory)][string]$OriginalCap,
  [Parameter(Mandatory)][string]$OutFile,
  [int]$HeaderSize = 0x800
)
$ErrorActionPreference = 'Stop'
$capBytes = [IO.File]::ReadAllBytes((Resolve-Path $OriginalCap))
$binBytes = [IO.File]::ReadAllBytes((Resolve-Path $Bin))

$origBody = $capBytes.Length - $HeaderSize
if ($binBytes.Length -ne $origBody) {
  throw ("Size mismatch: .bin is {0:N0} bytes but the original .CAP body is {1:N0} bytes." -f $binBytes.Length, $origBody)
}

$out = New-Object byte[] ($HeaderSize + $binBytes.Length)
[Array]::Copy($capBytes, 0, $out, 0, $HeaderSize)
[Array]::Copy($binBytes, 0, $out, $HeaderSize, $binBytes.Length)
[IO.File]::WriteAllBytes($OutFile, $out)

Write-Host ("Wrote {0} ({1:N0} bytes)" -f $OutFile, $out.Length)
