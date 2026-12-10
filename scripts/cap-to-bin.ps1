<#
.SYNOPSIS
  Strips the 2048-byte Asus capsule header from a .CAP file, giving a raw SPI image (.bin).

.EXAMPLE
  .\cap-to-bin.ps1 -Path Z97-A-ASUS-2801.CAP
  # writes Z97-A-ASUS-2801.bin next to it
#>
param(
  [Parameter(Mandatory)][string]$Path,
  [string]$OutFile,
  [int]$HeaderSize = 0x800
)
$ErrorActionPreference = 'Stop'
$bytes = [IO.File]::ReadAllBytes((Resolve-Path $Path))
$body  = $bytes.Length - $HeaderSize

if ($body -le 0) { throw "File is smaller than the $HeaderSize-byte header." }
if (($body % 1MB) -ne 0) {
  Write-Warning ("After removing the header the image is {0:N0} bytes, which is not a whole number of MB. Is this really an Asus .CAP?" -f $body)
}

if (-not $OutFile) { $OutFile = [IO.Path]::ChangeExtension((Resolve-Path $Path), '.bin') }
$out = New-Object byte[] $body
[Array]::Copy($bytes, $HeaderSize, $out, 0, $body)
[IO.File]::WriteAllBytes($OutFile, $out)

Write-Host ("Wrote {0} ({1:N0} bytes, {2} MB)" -f $OutFile, $body, ($body / 1MB))
