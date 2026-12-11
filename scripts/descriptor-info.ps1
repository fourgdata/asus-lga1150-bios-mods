<#
.SYNOPSIS
  Decodes the Intel flash descriptor (IFD v1, used by 8/9-series PCHs) of a raw image or
  an Asus .CAP: flash map, SPI component settings, region table, master access rights,
  PCH strap table, and whether the descriptor is locked.

.DESCRIPTION
  Layout (Intel 8/9-series PCH datasheets, "Serial Peripheral Interface", and coreboot's ifdtool):

    0x010  FLVALSIG  0x0FF0A55A
    0x014  FLMAP0    [7:0] FCBA  [9:8] NC   [23:16] FRBA  [26:24] NR
    0x018  FLMAP1    [7:0] FMBA  [15:8] NM  [23:16] FISBA [31:24] ISL
    0x01C  FLMAP2    [7:0] FMSBA [15:8] MSL
    FCBA   FLCOMP    [2:0] comp1 density [5:3] comp2 density, SPI clock fields
    FRBA   FLREGn    [14:0] base >> 12   [30:16] limit >> 12
    FMBA   FLMSTRn   [15:0] requester ID [23:16] read mask [31:24] write mask
    0xEFC  FLUMAP1   [7:0] VTBA  [15:8] VTL   (VSCC table)

  Every *BA field is an address bits [11:4], so the real offset is the value << 4.

.EXAMPLE
  .\descriptor-info.ps1 -Path dump.bin
#>
param([Parameter(Mandatory)][string]$Path)
$ErrorActionPreference = 'Stop'
$b = [IO.File]::ReadAllBytes((Resolve-Path $Path))
$off = if ((($b.Length - 0x800) % 1MB) -eq 0 -and ($b.Length % 1MB) -ne 0) { 0x800 } else { 0 }

function D([int]$o) { [BitConverter]::ToUInt32($b, $off + $o) }
function Bits([uint32]$v, [int]$lo, [int]$n) { ($v -shr $lo) -band ((1 -shl $n) - 1) }
function Hex([long]$v, [int]$w = 6) { '0x' + $v.ToString("X$w") }

if ((D 0x10) -ne 0x0FF0A55A) { Write-Host "No flash descriptor (signature at 0x10 is $(Hex (D 0x10) 8))." -ForegroundColor Red; exit 1 }

$m0 = D 0x14; $m1 = D 0x18; $m2 = D 0x1C
$fcba  = (Bits $m0 0 8) -shl 4;  $nc = (Bits $m0 8 2) + 1
$frba  = (Bits $m0 16 8) -shl 4; $nr = (Bits $m0 24 3) + 1
$fmba  = (Bits $m1 0 8) -shl 4;  $nm = (Bits $m1 8 3) + 1
$fisba = (Bits $m1 16 8) -shl 4; $isl = Bits $m1 24 8
$fmsba = (Bits $m2 0 8) -shl 4;  $msl = Bits $m2 8 8

Write-Host "== Flash map" -ForegroundColor Cyan
"  FLMAP0 {0}  components {1}, component table at {2}, {3} regions, region table at {4}" -f (Hex $m0 8), $nc, (Hex $fcba 3), $nr, (Hex $frba 3)
"  FLMAP1 {0}  {1} masters at {2}, {3} PCH straps at {4}" -f (Hex $m1 8), $nm, (Hex $fmba 3), $isl, (Hex $fisba 3)
"  FLMAP2 {0}  {1} processor straps at {2}" -f (Hex $m2 8), $msl, (Hex $fmsba 3)

Write-Host "`n== SPI component (FLCOMP)" -ForegroundColor Cyan
$fc = D $fcba
$dens = @{ 0 = '512 KB'; 1 = '1 MB'; 2 = '2 MB'; 3 = '4 MB'; 4 = '8 MB'; 5 = '16 MB' }
$freq = @{ 0 = '20 MHz'; 1 = '33 MHz'; 2 = '48 MHz'; 4 = '50 MHz'; 6 = '17 MHz' }
function Freq($c) { if ($freq.ContainsKey([int]$c)) { $freq[[int]$c] } else { "code $c (unknown)" } }
function Dens($c) { if ($dens.ContainsKey([int]$c)) { $dens[[int]$c] } else { "code $c (unknown)" } }
"  FLCOMP {0}" -f (Hex $fc 8)
"  Chip 1 size      {0}" -f (Dens (Bits $fc 0 3))
if ($nc -gt 1) { "  Chip 2 size      {0}" -f (Dens (Bits $fc 3 3)) }
"  Read clock       {0}" -f (Freq (Bits $fc 17 3))
"  Fast read        {0}, {1}" -f $(if (Bits $fc 20 1) { 'supported' } else { 'off' }), (Freq (Bits $fc 21 3))
"  Write/erase      {0}" -f (Freq (Bits $fc 24 3))
"  Read ID/status   {0}" -f (Freq (Bits $fc 27 3))
"  Dual output read {0}" -f $(if (Bits $fc 30 1) { 'yes' } else { 'no' })

Write-Host "`n== Regions (FLREG)" -ForegroundColor Cyan
$names = 'Descriptor', 'BIOS', 'ME', 'GbE', 'PDR'
$used = @{}
for ($i = 0; $i -lt [Math]::Min($nr, 5); $i++) {
  $r = D ($frba + 4*$i)
  $base = (Bits $r 0 15) -shl 12; $limit = ((Bits $r 16 15) -shl 12) -bor 0xFFF
  if ($limit -gt $base -and ($i -eq 0 -or $base -ne 0)) {
    $used[$i] = $true
    "  {0} {1,-10} {2} - {3}  {4,6:N0} KB" -f $i, $names[$i], (Hex $base), (Hex $limit), (($limit - $base + 1) / 1KB)
  } else { "  {0} {1,-10} unused ({2})" -f $i, $names[$i], (Hex $r 8) }
}

Write-Host "`n== Master access (FLMSTR)  R = read, W = write" -ForegroundColor Cyan
$masters = 'CPU/BIOS', 'ME', 'GbE'
"  {0,-9} {1}" -f '', (($names | ForEach-Object { $_.PadRight(11) }) -join '')
$access = @{}
for ($m = 0; $m -lt [Math]::Min($nm, 3); $m++) {
  $v = D ($fmba + 4*$m)
  $rd = Bits $v 16 8; $wr = Bits $v 24 8
  $cells = for ($i = 0; $i -lt 5; $i++) { ((('-', 'R')[(Bits $rd $i 1)]) + (('-', 'W')[(Bits $wr $i 1)])).PadRight(11) }
  "  {0,-9} {1} ({2})" -f $masters[$m], ($cells -join ''), (Hex $v 8)
  $access[$m] = @{ R = $rd; W = $wr }
}

Write-Host "`n== Lock status" -ForegroundColor Cyan
$cpuW = $access[0].W
$meW  = Bits $cpuW 2 1
$dW   = Bits $cpuW 0 1
if ($dW -or $meW) {
  Write-Host "  Descriptor UNLOCKED: the CPU can write the$(if($dW){' descriptor'})$(if($dW -and $meW){' and'})$(if($meW){' ME region'})." -ForegroundColor Yellow
  "  Intel FPT can flash the full chip from Windows. Fine for repairs, but lock it again afterwards."
} else {
  Write-Host "  Descriptor LOCKED (normal for retail Asus boards)." -ForegroundColor Green
  "  From Windows, only the BIOS$(if(Bits $cpuW 3 1){' and GbE regions'}else{' region'}) can be written. ME and descriptor changes need a CH341A."
}

Write-Host "`n== PCH straps (FISBA)" -ForegroundColor Cyan
if ($isl -eq 0) { "  none" } else {
  $line = @()
  for ($i = 0; $i -lt $isl; $i++) {
    $line += '{0:X8}' -f (D ($fisba + 4*$i))
    if ($line.Count -eq 6 -or $i -eq $isl - 1) { "  PCHSTRP{0,-2} {1}" -f ($i - $line.Count + 1), ($line -join ' '); $line = @() }
  }
}

$u1 = D 0xEFC; $vtba = (Bits $u1 0 8) -shl 4; $vtl = Bits $u1 8 8
Write-Host "`n== VSCC table (supported SPI chips)" -ForegroundColor Cyan
if ($vtl -eq 0 -or $u1 -eq 0xFFFFFFFF) { "  empty" } else {
  for ($i = 0; $i -lt $vtl / 2; $i++) {
    $jid = D ($vtba + 8*$i); $vscc = D ($vtba + 8*$i + 4)
    "  JEDEC ID {0:X2} {1:X2} {2:X2}  VSCC {3}" -f (Bits $jid 0 8), (Bits $jid 8 8), (Bits $jid 16 8), (Hex $vscc 8)
  }
}
