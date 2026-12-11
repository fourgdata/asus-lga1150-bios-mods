<#
.SYNOPSIS
  Walks every UEFI firmware volume (FV) in an image and lists its FFS files: GUID, type,
  size, name, and whether the header and data checksums are valid.

  Use it to confirm a mod landed: after inserting NvmExpressDxe, its GUID should be listed
  with both checksums OK. -Find shows only files with a given GUID.

.DESCRIPTION
  Structures (UEFI PI spec, vol. 3):

  Firmware volume header (EFI_FIRMWARE_VOLUME_HEADER), 0x38 bytes + block map
    0x00 ZeroVector[16]   0x10 FileSystemGuid   0x20 FvLength (u64)   0x28 "_FVH"
    0x2C Attributes       0x30 HeaderLength     0x32 Checksum (all u16 words sum to 0)
    0x34 ExtHeaderOffset  0x37 Revision         0x38 BlockMap { NumBlocks, Length } ... {0,0}

  FFS file header (EFI_FFS_FILE_HEADER), 0x18 bytes, files 8-byte aligned
    0x00 Name GUID   0x10 HeaderChecksum   0x11 FileChecksum   0x12 Type   0x13 Attributes
    0x14 Size[3]     0x17 State
    Header: all 24 bytes sum to 0 (mod 256), counting FileChecksum and State as 0.
    Data:   if attribute 0x40 is set, data bytes + FileChecksum sum to 0; otherwise
            FileChecksum must be 0xAA.
    State bits are inverted when the volume's erase polarity (attribute 0x800) is 1.

  Section header (EFI_COMMON_SECTION_HEADER), 4 bytes, sections 4-byte aligned
    0x00 Size[3]   0x03 Type   (0x15 = UI section: the file's name in UTF-16)

  Compressed sections (Aptio IV packs most DXE drivers in an LZMA volume) are reported
  but not expanded; open those in UEFITool.

.EXAMPLE
  .\fv-list.ps1 -Path modded.bin
  .\fv-list.ps1 -Path modded.bin -Find 5BE3BDF4-53CF-46A3-A6A9-73C34A6E5EE3
#>
param(
  [Parameter(Mandatory)][string]$Path,
  [string]$Find
)
$ErrorActionPreference = 'Stop'
$b = [IO.File]::ReadAllBytes((Resolve-Path $Path))

function U8([long]$o)  { [int]$b[$o] }
function U16([long]$o) { [int][BitConverter]::ToUInt16($b, $o) }
function U24([long]$o) { [int]$b[$o] -bor ([int]$b[$o+1] -shl 8) -bor ([int]$b[$o+2] -shl 16) }
function U32([long]$o) { [long][BitConverter]::ToUInt32($b, $o) }
function Get-Guid([long]$o) { $g = New-Object byte[] 16; [Array]::Copy($b, $o, $g, 0, 16); ([Guid]::new($g)).ToString().ToUpper() }
function Sum8([long]$o, [long]$n) { $s = 0; for ($i = 0; $i -lt $n; $i++) { $s += $b[$o + $i] }; $s -band 0xFF }
function Align([long]$v, [int]$a) { ($v + $a - 1) -band (-bnot ($a - 1)) }

$known = @{
  '17088572-377F-44EF-8F4E-B09FFF46A070' = 'Microcode (Aptio)'
  '5BE3BDF4-53CF-46A3-A6A9-73C34A6E5EE3' = 'NvmExpressDxe'
  'A062CF1F-8473-4AA3-8793-600BC4FFE9A8' = 'CSMCORE (Aptio)'
  'FFFFFFFF-FFFF-FFFF-FFFF-FFFFFFFFFFFF' = 'Pad file'
}
$fsNames = @{
  '8C8CE578-8A3D-4F1C-9935-896185C32DD3' = 'FFS v2'
  '5473C07A-3DCB-4DCA-BD6F-1E9689E7349A' = 'FFS v3'
  'FFF12B8D-7696-4C8B-A985-2747075B4F50' = 'NVRAM'
}
$types = @{ 0x01 = 'RAW'; 0x02 = 'FREEFORM'; 0x03 = 'SEC_CORE'; 0x04 = 'PEI_CORE'; 0x05 = 'DXE_CORE'
            0x06 = 'PEIM'; 0x07 = 'DRIVER'; 0x08 = 'PEIM_DRIVER'; 0x09 = 'APPLICATION'; 0x0A = 'SMM'
            0x0B = 'FV_IMAGE'; 0x0C = 'SMM_DXE'; 0x0D = 'SMM_CORE'; 0xF0 = 'PAD' }
$sectionTypes = 0x01, 0x02, 0x10, 0x11, 0x12, 0x13, 0x14, 0x15, 0x16, 0x17, 0x18, 0x19, 0x1A, 0x1B, 0x1C

# Lists the sections of a file and returns its name (UI section) or a note about compression
function Get-FileName([long]$start, [long]$end) {
  $o = $start
  while ($o + 4 -le $end) {
    $size = U24 $o; $type = U8 ($o + 3)
    if ($size -lt 4 -or $size -eq 0xFFFFFF -or ($o + $size) -gt $end -or $sectionTypes -notcontains $type) { return $null }
    switch ($type) {
      0x15 { return [Text.Encoding]::Unicode.GetString($b, $o + 4, $size - 4).TrimEnd([char]0) }
      0x01 { return '(compressed section, not expanded)' }
      0x02 {
        $g = Get-Guid ($o + 4)
        if ($g -eq 'EE4E5898-3914-4259-9D6E-DC7BD79403CF') { return '(LZMA compressed, not expanded)' }
      }
    }
    $o = Align ($o + $size) 4
  }
  $null
}

$latin1 = [Text.Encoding]::GetEncoding(28591).GetString($b)
$volumes = 0; $bad = 0; $hits = 0
$idx = $latin1.IndexOf('_FVH', [StringComparison]::Ordinal)
while ($idx -ge 0) {
  $fv = $idx - 0x28
  $next = $latin1.IndexOf('_FVH', $idx + 4, [StringComparison]::Ordinal)
  if ($fv -lt 0) { $idx = $next; continue }
  $len = [BitConverter]::ToUInt64($b, $fv + 0x20); $hlen = U16 ($fv + 0x30)
  if ($len -lt $hlen -or ($fv + $len) -gt $b.Length -or $hlen -lt 0x48 -or ($hlen % 2)) { $idx = $next; continue }

  $hsum = 0; for ($i = 0; $i -lt $hlen; $i += 2) { $hsum += U16 ($fv + $i) }
  $hdrOk = ($hsum -band 0xFFFF) -eq 0
  $attr = U32 ($fv + 0x2C); $polarity = ($attr -band 0x800) -ne 0
  $fs = Get-Guid ($fv + 0x10)
  $fsName = if ($fsNames.ContainsKey($fs)) { $fsNames[$fs] } else { $fs }
  $volumes++
  Write-Host ("`nVolume at 0x{0:X6}, {1:N0} KB, {2}, header checksum {3}" -f $fv, ($len / 1KB), $fsName, $(if ($hdrOk) { 'OK' } else { 'BAD' })) -ForegroundColor Cyan
  if (-not $hdrOk) { $bad++ }
  if ($fsName -notlike 'FFS*') { $idx = $next; continue }   # NVRAM and unknown volumes have no FFS files

  $ext = U16 ($fv + 0x34)
  $o = if ($ext) { Align ($fv + $ext + (U32 ($fv + $ext + 0x10))) 8 } else { Align ($fv + $hlen) 8 }
  $end = $fv + $len
  $rows = @()
  while ($o + 0x18 -le $end) {
    $blank = $true; for ($i = 0; $i -lt 0x18; $i++) { if ($b[$o + $i] -ne 0xFF) { $blank = $false; break } }
    if ($blank) { break }   # erased flash: start of the volume's free space
    $size = U24 ($o + 0x14)
    if ($size -lt 0x18 -or ($o + $size) -gt $end) { Write-Host ("  0x{0:X6}  broken file header (size {1})" -f $o, $size) -ForegroundColor Red; $bad++; break }
    $guid = Get-Guid $o; $type = U8 ($o + 0x12); $fattr = U8 ($o + 0x13)
    $state = U8 ($o + 0x17); if ($polarity) { $state = (-bnot $state) -band 0xFF }

    $hs = (Sum8 $o 0x18) - (U8 ($o + 0x11)) - (U8 ($o + 0x17))
    $hOk = ($hs -band 0xFF) -eq 0
    if ($fattr -band 0x40) { $dOk = ((Sum8 ($o + 0x18) ($size - 0x18)) + (U8 ($o + 0x11))) -band 0xFF; $dOk = $dOk -eq 0 }
    else { $dOk = (U8 ($o + 0x11)) -eq 0xAA }

    $name = if ($type -eq 0x01) { $null } else { Get-FileName ($o + 0x18) ($o + $size) }
    if (-not $name -and $known.ContainsKey($guid)) { $name = $known[$guid] }
    $status = if ($state -band 0x08) { 'deleted' } elseif ($state -band 0x04) { '' } else { 'incomplete' }

    if (-not $Find -or $guid -eq $Find.ToUpper()) {
      $hits++
      $rows += [pscustomobject]@{
        Offset = '0x{0:X6}' -f $o; Type = $(if ($types.ContainsKey($type)) { $types[$type] } else { '0x{0:X2}' -f $type })
        GUID = $guid; Size = $size; Header = $(if ($hOk) { 'OK' } else { 'BAD' }); Data = $(if ($dOk) { 'OK' } else { 'BAD' })
        Name = (($name, $status) | Where-Object { $_ }) -join ' '
      }
    }
    if (-not ($hOk -and $dOk)) { $bad++ }
    $o = Align ($o + $size) 8
  }
  if ($rows) { $rows | Format-Table -AutoSize Offset, Type, GUID, Size, Header, Data, Name | Out-String -Width 220 | Write-Host }
  elseif (-not $Find) { Write-Host '  (empty)' }
  $idx = $next
}

if ($volumes -eq 0) { Write-Host 'No firmware volumes found.' -ForegroundColor Red; exit 1 }
if ($Find -and $hits -eq 0) { Write-Host "`nNo file with GUID $Find." -ForegroundColor Yellow; exit 1 }
if ($bad) { Write-Host "`n$bad checksum or structure problem(s) found." -ForegroundColor Red; exit 1 }
Write-Host "`n$volumes volume(s), all checksums OK." -ForegroundColor Green
