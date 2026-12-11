<#
.SYNOPSIS
  Wraps a UEFI driver (.efi) into an FFS file that UEFITool or MMTool can insert into a BIOS,
  the same job EDK2's GenSec + GenFfs do.

.DESCRIPTION
  Output for -Type Driver (FFS type 0x07, EFI_FV_FILETYPE_DRIVER):

    FFS header (24 bytes)
      section 0x13 DXE_DEPEX   dependency: MP services AND variable AND variable-write
      section 0x10 PE32        the .efi
      section 0x15 UI          the name, UTF-16

  -Type Application (0x09) has no DEPEX section.

  Depex opcodes (UEFI PI spec vol. 2): 0x02 PUSH <GUID>, 0x03 AND, 0x08 END.

  The state byte is written for a volume with erase polarity 1 (Asus Aptio IV volumes):
  0xF8 = header + data valid, bits inverted. Check the file in UEFITool after inserting.

.EXAMPLE
  .\make-ffs.ps1 -Path AutoBinDxe-z87a.efi -OutFile AutoBinDxe.ffs
  .\fv-list.ps1 -Path modded.bin -Find 50D0008A-6471-478D-8F6A-C738EB665715
#>
param(
  [Parameter(Mandatory)][string]$Path,
  [Parameter(Mandatory)][string]$OutFile,
  [string]$Guid = '50D0008A-6471-478D-8F6A-C738EB665715',
  [string]$Name = 'AutoBinDxe',
  [ValidateSet('Driver', 'Application')][string]$Type = 'Driver',
  [string[]]$Depex = @(
    '3FDDA605-A76E-4F46-AD29-12F4531B3D08',   # gEfiMpServiceProtocolGuid
    '1E5668E2-8481-11D4-BCF1-0080C73C8881',   # gEfiVariableArchProtocolGuid
    '6441F818-6362-4E44-B570-7DBA31DD2453'    # gEfiVariableWriteArchProtocolGuid
  ),
  [ValidateSet(0, 1)][int]$ErasePolarity = 1
)
$ErrorActionPreference = 'Stop'

$pe = [IO.File]::ReadAllBytes((Resolve-Path $Path))

# --- check it's an x64 EFI image of the right kind ---
if ($pe.Length -lt 0x200 -or $pe[0] -ne 0x4D -or $pe[1] -ne 0x5A) { throw "$Path is not a PE file (no MZ header)." }
$peOff = [BitConverter]::ToInt32($pe, 0x3C)
if ($peOff -lt 0x40 -or $peOff + 0x60 -gt $pe.Length -or [BitConverter]::ToUInt32($pe, $peOff) -ne 0x00004550) { throw "No PE signature at 0x{0:X}." -f $peOff }
$machine   = [BitConverter]::ToUInt16($pe, $peOff + 4)
$optMagic  = [BitConverter]::ToUInt16($pe, $peOff + 24)
$subsystem = [BitConverter]::ToUInt16($pe, $peOff + 24 + 68)
if ($machine -ne 0x8664 -or $optMagic -ne 0x20B) { throw "Not an x64 (PE32+) image: machine 0x{0:X4}, magic 0x{1:X3}." -f $machine, $optMagic }
$wantSub = @{ Driver = 11; Application = 10 }[$Type]
$subNames = @{ 10 = 'EFI application'; 11 = 'EFI boot service driver'; 12 = 'EFI runtime driver' }
if ($subsystem -ne $wantSub) {
  throw "PE subsystem is {0} ({1}), but -Type {2} needs {3} ({4})." -f $subsystem, $subNames[[int]$subsystem], $Type, $wantSub, $subNames[$wantSub]
}

function New-Section([int]$secType, [byte[]]$data) {
  $n = 4 + $data.Length
  if ($n -gt 0xFFFFFF) { throw "Section too large for a 24-bit size." }
  $s = New-Object byte[] $n
  $s[0] = $n -band 0xFF; $s[1] = ($n -shr 8) -band 0xFF; $s[2] = ($n -shr 16) -band 0xFF; $s[3] = $secType
  [Array]::Copy($data, 0, $s, 4, $data.Length)
  , $s
}
function Join-Sections([object[]]$sections) {   # each section starts on a 4-byte boundary
  $ms = New-Object IO.MemoryStream
  foreach ($s in $sections) {
    while ($ms.Length % 4) { $ms.WriteByte(0) }
    $ms.Write($s, 0, $s.Length)
  }
  , $ms.ToArray()
}

$sections = @()
if ($Type -eq 'Driver') {
  $dx = New-Object IO.MemoryStream
  for ($i = 0; $i -lt $Depex.Count; $i++) {
    $dx.WriteByte(0x02); $g = [Guid]::Parse($Depex[$i]).ToByteArray(); $dx.Write($g, 0, 16)
    if ($i -gt 0) { $dx.WriteByte(0x03) }
  }
  if ($Depex.Count -eq 0) { $dx.WriteByte(0x06) }   # TRUE
  $dx.WriteByte(0x08)
  $sections += , (New-Section 0x13 $dx.ToArray())
}
$sections += , (New-Section 0x10 $pe)
$sections += , (New-Section 0x15 ([Text.Encoding]::Unicode.GetBytes("$Name`0")))
$body = Join-Sections $sections

$size = 0x18 + $body.Length
if ($size -gt 0xFFFFFF) { throw "File too large for an FFS v2 header." }
$f = New-Object byte[] $size
[Array]::Copy([Guid]::Parse($Guid).ToByteArray(), 0, $f, 0, 16)
$f[0x12] = $(if ($Type -eq 'Driver') { 0x07 } else { 0x09 })
$f[0x13] = 0x00                                           # no attributes: data checksum = 0xAA
$f[0x14] = $size -band 0xFF; $f[0x15] = ($size -shr 8) -band 0xFF; $f[0x16] = ($size -shr 16) -band 0xFF
$sum = 0; for ($i = 0; $i -lt 0x18; $i++) { $sum += $f[$i] }  # IntegrityCheck and State still 0
$f[0x10] = (0x100 - ($sum -band 0xFF)) -band 0xFF
$f[0x11] = 0xAA
$f[0x17] = $(if ($ErasePolarity) { 0xF8 } else { 0x07 })
[Array]::Copy($body, 0, $f, 0x18, $body.Length)

[IO.File]::WriteAllBytes($OutFile, $f)
"Wrote {0}: {1:N0} bytes, type {2}, GUID {3}, name {4}" -f $OutFile, $size, $Type.ToUpper(), $Guid.ToUpper(), $Name
"Insert it after the last DXE driver in the volume that holds CSMCORE (see docs/auto-binning.md)."
