<#
.SYNOPSIS
  Lists Intel microcode updates in a file: a single microcode file (like microcode/06-3c-03)
  or a whole BIOS image (.bin / .CAP), which is scanned for microcode headers.

  For each update it prints the CPUID, platform flags, revision, date, size and whether the
  checksum is valid, so you can compare a BIOS before and after a microcode mod.

  Header layout (Intel SDM vol. 3, "Microcode Update Facilities"):
    +0 header version (1)   +4 update revision   +8 date (BCD, mmddyyyy)   +12 CPUID
    +16 checksum            +20 loader rev (1)   +24 platform flags        +28 data size
    +32 total size          (all 32-bit dwords of the update sum to 0)

.EXAMPLE
  .\microcode-info.ps1 -Path ..\microcode\06-3c-03
  .\microcode-info.ps1 -Path Z97-A-ASUS-2801.CAP
#>
param([Parameter(Mandatory)][string]$Path)
$ErrorActionPreference = 'Stop'
$b = [IO.File]::ReadAllBytes((Resolve-Path $Path))

function U32([int]$o) { [BitConverter]::ToUInt32($b, $o) }
function Test-Bcd([uint32]$v) { ('{0:X8}' -f $v) -match '^[0-9]{8}$' }

$cpuNames = @{
  0x306C3 = "Haswell / Haswell Refresh / Devil's Canyon / Xeon E3 v3"
  0x40671 = 'Broadwell desktop / Xeon E3 v4'
  0x40651 = 'Haswell ULT (mobile)'
  0x306F2 = 'Haswell-E / Xeon E5 v3'
}

$found = New-Object System.Collections.Generic.List[object]
$o = 0
while ($o -le $b.Length - 48) {
  if ((U32 $o) -eq 1 -and (U32 ($o + 20)) -eq 1) {
    $date  = U32 ($o + 8)
    $sig   = U32 ($o + 12)
    $data  = U32 ($o + 28)
    $total = U32 ($o + 32)
    if ($total -eq 0) { $total = 2048; $data = 2000 }   # old-style updates: fixed 2 KB
    $year  = $date -band 0xFFFF
    $ok = (Test-Bcd $date) -and $year -ge 0x1995 -and $year -le 0x2099 -and $sig -ne 0 -and
          ($total % 1024) -eq 0 -and $total -le 0x100000 -and ($o + $total) -le $b.Length -and $data -lt $total
    if ($ok) {
      $sum = [uint64]0
      for ($i = 0; $i -lt $total; $i += 4) { $sum += U32 ($o + $i) }
      $dateText = '{0:X4}-{1:X2}-{2:X2}' -f $year, (($date -shr 24) -band 0xFF), (($date -shr 16) -band 0xFF)
      $found.Add([pscustomobject]@{
        Offset    = '0x{0:X}' -f $o
        CPUID     = '{0:X5}' -f $sig
        Platforms = '0x{0:X2}' -f (U32 ($o + 24))
        Revision  = '0x{0:X}' -f (U32 ($o + 4))
        Date      = $dateText
        Size      = $total
        Checksum  = if (($sum % 4294967296) -eq 0) { 'OK' } else { 'BAD' }
        CPU       = $cpuNames[[int]$sig]
      })
      $o += $total
      continue
    }
  }
  $o += 0x10   # microcode updates are 16-byte aligned
}

if ($found.Count -eq 0) { Write-Host "No Intel microcode updates found in $Path"; exit 1 }
$found | Format-Table -AutoSize Offset, CPUID, Platforms, Revision, Date, Size, Checksum, CPU
