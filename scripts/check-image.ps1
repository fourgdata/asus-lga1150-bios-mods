<#
.SYNOPSIS
  Quick sanity checks on a BIOS image before flashing: size, CAP header, Intel flash
  descriptor, region map, GbE MAC address, and how much of the image is blank (0xFF).

.EXAMPLE
  .\check-image.ps1 -Path dump.bin
  .\check-image.ps1 -Path Z97-A-ASUS-2801.CAP
#>
param([Parameter(Mandatory)][string]$Path)
$ErrorActionPreference = 'Stop'
$b = [IO.File]::ReadAllBytes((Resolve-Path $Path))
$problems = 0
function Ok($m){ Write-Host "[ OK ] $m" -ForegroundColor Green }
function Bad($m){ Write-Host "[FAIL] $m" -ForegroundColor Red; $script:problems++ }
function Info($m){ Write-Host "[INFO] $m" }

# --- size / CAP header ---
$off = 0
if ((($b.Length - 0x800) % 1MB) -eq 0 -and ($b.Length % 1MB) -ne 0) {
  $off = 0x800; Info ("Looks like an Asus .CAP (2048-byte header + {0} MB image)" -f (($b.Length - 0x800)/1MB))
} elseif (($b.Length % 1MB) -eq 0) {
  Info ("Raw image, {0} MB" -f ($b.Length/1MB))
} else {
  Bad ("Unexpected size {0:N0} bytes: neither a raw image nor a .CAP" -f $b.Length)
}
$size = $b.Length - $off
if ($size -eq 8MB) { Ok "Image is 8 MB, which is typical for these boards" } else { Info ("Image is {0} MB (8 MB is typical for these boards)" -f ($size/1MB)) }

# --- flash descriptor ---
$sig = [BitConverter]::ToUInt32($b, $off + 0x10)
if ($sig -ne 0x0FF0A55A) {
  Bad "No Intel flash descriptor signature at 0x10 (expected 5A A5 F0 0F). The start of the image may be erased or corrupt."
} else {
  Ok "Flash descriptor signature found"
  $flmap0 = [BitConverter]::ToUInt32($b, $off + 0x14)
  $frba   = (($flmap0 -shr 16) -band 0xFF) -shl 4
  $names  = 'Descriptor','BIOS','ME','GbE','PDR'
  $regions = @{}
  for ($i = 0; $i -lt 5; $i++) {
    $flreg = [BitConverter]::ToUInt32($b, $off + $frba + 4*$i)
    $base  = ($flreg -band 0x7FFF) -shl 12
    $limit = ((($flreg -shr 16) -band 0x7FFF) -shl 12) -bor 0xFFF
    if ($limit -gt $base -and ($i -eq 0 -or $base -ne 0)) {   # unused regions have base > limit (or are zeroed)
      $regions[$names[$i]] = @($base, $limit)
      Info ("  {0,-10} 0x{1:X6} - 0x{2:X6}  ({3:N0} KB)" -f $names[$i], $base, $limit, (($limit - $base + 1)/1KB))
      if ($limit -ge $size) { Bad ("  {0} region runs past the end of the image" -f $names[$i]) }
    }
  }
  # --- GbE MAC ---
  if ($regions.ContainsKey('GbE')) {
    $g = $off + $regions['GbE'][0]
    $mac = ($b[$g..($g+5)] | ForEach-Object { '{0:X2}' -f $_ }) -join ':'
    if ($mac -eq '88:88:88:88:87:88' -or $mac -eq 'FF:FF:FF:FF:FF:FF' -or $mac -eq '00:00:00:00:00:00') {
      Bad "GbE MAC is $mac, a placeholder or blank value. Restore your board's MAC (see docs/recovery.md)."
    } else { Ok "GbE MAC address: $mac" }
  }
}

# --- blank space ---
$s  = [Text.Encoding]::GetEncoding(28591).GetString($b, $off, $size)   # 1 byte = 1 char, fast to count
$ff = $s.Length - $s.Replace([string][char]0xFF, '').Length
$pct = [Math]::Round(100 * $ff / $size, 1)
if ($pct -gt 90) { Bad "$pct% of the image is 0xFF, so it's mostly blank (erased chip or failed read)." } else { Info "$pct% of the image is 0xFF (free space)" }

Info ("SHA256: {0}" -f (Get-FileHash -Algorithm SHA256 -LiteralPath (Resolve-Path $Path)).Hash)
if ($problems) { Write-Host "`n$problems problem(s) found. Don't flash this image yet." -ForegroundColor Red; exit 1 }
Write-Host "`nNo problems found by these checks. Still open it in UEFITool before flashing." -ForegroundColor Green
