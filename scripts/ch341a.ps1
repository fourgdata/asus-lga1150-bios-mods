<#
.SYNOPSIS
  Safe CH341A read / write / verify wrapper around flashrom.

.DESCRIPTION
  read   : reads the chip twice and only keeps the dump if both reads match.
  write  : checks the image first (check-image.ps1), makes a backup read, then
           erases + writes + verifies. With -BiosRegionOnly only the BIOS region is
           written (use this for coreboot builds), the rest of the chip is left as is.
  verify : compares the chip against a file without writing.

  Needs flashrom for Windows (https://www.flashrom.org/) on PATH or passed with -Flashrom,
  and the CH341A driver installed (WinUSB via Zadig, as the flashrom docs describe).

.EXAMPLE
  .\ch341a.ps1 read   -File backup.bin
  .\ch341a.ps1 write  -File rebuilt.bin
  .\ch341a.ps1 verify -File rebuilt.bin -Chip "W25Q64BV/W25Q64CV/W25Q64FV"
#>
param(
  [Parameter(Mandatory, Position = 0)][ValidateSet('read', 'write', 'verify')][string]$Action,
  [Parameter(Mandatory)][string]$File,
  [string]$Chip,                       # only needed if flashrom finds several matching chips
  [string]$Flashrom = 'flashrom',
  [switch]$Force,                      # write even if check-image.ps1 reports problems
  [switch]$BiosRegionOnly              # write only the BIOS region (keeps descriptor, ME and GbE on the chip)
)
$ErrorActionPreference = 'Stop'

function Invoke-Flashrom([string[]]$FrArgs) {
  $all = @('-p', 'ch341a_spi') + $(if ($Chip) { @('-c', $Chip) } else { @() }) + $FrArgs
  Write-Host "> $Flashrom $($all -join ' ')" -ForegroundColor DarkGray
  & $Flashrom @all
  if ($LASTEXITCODE -ne 0) { throw "flashrom failed (exit $LASTEXITCODE). Check the clip, the chip name and the driver." }
}

function Read-Chip([string]$Out) { Invoke-Flashrom @('-r', $Out) }

switch ($Action) {
  'read' {
    $tmp1 = "$File.read1"; $tmp2 = "$File.read2"
    Read-Chip $tmp1
    Read-Chip $tmp2
    $h1 = (Get-FileHash $tmp1 -Algorithm SHA256).Hash
    $h2 = (Get-FileHash $tmp2 -Algorithm SHA256).Hash
    if ($h1 -ne $h2) {
      throw "The two reads differ ($h1 vs $h2). Reseat the clip (pin 1 = dot / red wire) and try again. Both reads were kept."
    }
    Move-Item -Force $tmp1 $File; Remove-Item $tmp2
    Write-Host "Read OK, both reads match. Saved $File (SHA256 $h1)" -ForegroundColor Green
  }
  'write' {
    $check = Join-Path $PSScriptRoot 'check-image.ps1'
    & powershell -NoProfile -ExecutionPolicy Bypass -File $check -Path $File
    if ($LASTEXITCODE -ne 0 -and -not $Force -and -not $BiosRegionOnly) { throw "check-image.ps1 found problems. Fix the image first, or re-run with -Force if you're sure." }
    $len = (Get-Item $File).Length
    if (($len % 1MB) -ne 0) { throw "$File is $len bytes. Programmers need the raw image: convert a .CAP with cap-to-bin.ps1 first." }

    $backup = "backup-before-write-{0:yyyyMMdd-HHmmss}.bin" -f (Get-Date)
    Write-Host "Backing up the current chip contents to $backup ..."
    Read-Chip $backup
    Write-Host "Writing $File (flashrom erases, writes and verifies) ..."
    if ($BiosRegionOnly) { Invoke-Flashrom @('--ifd', '-i', 'bios', '-w', $File) } else { Invoke-Flashrom @('-w', $File) }
    Write-Host "Write and verify OK. Keep $backup in case you need to go back." -ForegroundColor Green
  }
  'verify' {
    Invoke-Flashrom @('-v', $File)
    Write-Host "Chip matches $File" -ForegroundColor Green
  }
}
