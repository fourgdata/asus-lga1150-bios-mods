<#
.SYNOPSIS
  Shows or changes the settings built into AutoBinDxe.efi / AutoBinApp.efi, by patching
  their "AUTOBIN1" config block. Run it on the .efi BEFORE wrapping it with make-ffs.ps1.

.DESCRIPTION
  AutoBin can't know where your BIOS keeps "Active Processor Cores" and "Hyper-threading"
  until you tell it. Find both offsets in the Setup variable with IFRExtractor (see
  docs/auto-binning.md), then:

    .\autobin-config.ps1 -Path AutoBinDxe.efi -OutFile AutoBinDxe-z87a.efi `
                         -CoresOffset 0x1A3 -HtOffset 0x1A5 -Apply

  Without -Apply, AutoBin only reports what it would do (safe first run).

  Config block layout (firmware/AutoBinPkg/AutoBin/AutoBin.h, AUTOBIN_CONFIG):
    0x00 "AUTOBIN1"  0x08 Version  0x0C Flags  0x10 SetupGuid  0x20 SetupName[16] (UTF-16)
    0x40 CoresOffset 0x42 HtOffset 0x44 HtEnabledValue 0x45 HtDisabledValue 0x46 CoresAllValue
    0x48 TestIterations 0x4C TimeoutUs 0x50 SimulateFailMask

.EXAMPLE
  .\autobin-config.ps1 -Path AutoBinApp.efi                           # show current settings
  .\autobin-config.ps1 -Path AutoBinApp.efi -OutFile t.efi -SimulateFail 3   # test run: CPU 3 "fails"
#>
param(
  [Parameter(Mandatory)][string]$Path,
  [string]$OutFile,
  [string]$CoresOffset,
  [string]$HtOffset,
  [switch]$Apply,
  [switch]$ReportOnly,
  [switch]$LongTest,
  [switch]$ShortTest,
  [switch]$TrustGaps,
  [switch]$Disable,
  [switch]$Enable,
  [int]$Iterations,
  [int]$TimeoutMs,
  [string]$SimulateFail,
  [string]$SetupName,
  [string]$SetupGuid,
  [string]$HtEnabledValue,
  [string]$HtDisabledValue,
  [string]$CoresAllValue
)
$ErrorActionPreference = 'Stop'

function ConvertTo-Number([string]$s) {
  if ($s -match '^0x[0-9a-fA-F]+$') { return [Convert]::ToInt32($s.Substring(2), 16) }
  if ($s -match '^[0-9]+$') { return [int]$s }
  throw "Not a number: $s (use decimal or 0x hex)"
}

$b = [IO.File]::ReadAllBytes((Resolve-Path $Path))
if ($b.Length -lt 2 -or $b[0] -ne 0x4D -or $b[1] -ne 0x5A) {
  throw "$Path isn't a PE/.efi file. Patch the .efi before make-ffs.ps1 (an FFS file's checksum would break)."
}

$latin1 = [Text.Encoding]::GetEncoding(28591).GetString($b)
$o = $latin1.IndexOf('AUTOBIN1', [StringComparison]::Ordinal)
if ($o -lt 0) { throw "No AUTOBIN1 config block found. Is this an AutoBin build?" }
if ($latin1.IndexOf('AUTOBIN1', $o + 8, [StringComparison]::Ordinal) -ge 0) { throw "More than one AUTOBIN1 block found; refusing to guess." }
if ($o + 0x54 -gt $b.Length) { throw "Config block is cut off at the end of the file." }
$version = [BitConverter]::ToUInt32($b, $o + 8)
if ($version -ne 1) { throw "Config version $version is not supported by this script (expected 1)." }

function U16([int]$at) { [int][BitConverter]::ToUInt16($b, $o + $at) }
function U32([int]$at) { [long][BitConverter]::ToUInt32($b, $o + $at) }
function Set-U16([int]$at, [int]$v) { [Array]::Copy([BitConverter]::GetBytes([uint16]$v), 0, $b, $o + $at, 2) }
function Set-U32([int]$at, [long]$v) { [Array]::Copy([BitConverter]::GetBytes([uint32]$v), 0, $b, $o + $at, 4) }

$changed = $false
$flags = U32 0x0C
function Set-Flag([int]$bit, [bool]$on) { if ($on) { $script:flags = $script:flags -bor $bit } else { $script:flags = $script:flags -band (-bnot $bit) } }
if ($Enable)     { Set-Flag 1 $true;  $changed = $true }
if ($Disable)    { Set-Flag 1 $false; $changed = $true }
if ($Apply)      { Set-Flag 2 $true;  $changed = $true }
if ($ReportOnly) { Set-Flag 2 $false; $changed = $true }
if ($LongTest)   { Set-Flag 4 $true;  $changed = $true }
if ($ShortTest)  { Set-Flag 4 $false; $changed = $true }
if ($TrustGaps)  { Set-Flag 8 $true;  $changed = $true }
if ($Apply -and $ReportOnly) { throw "Use -Apply or -ReportOnly, not both." }
Set-U32 0x0C $flags

if ($CoresOffset) { $v = ConvertTo-Number $CoresOffset; if ($v -gt 0xFFFE) { throw "CoresOffset too large" }; Set-U16 0x40 $v; $changed = $true }
if ($HtOffset)    { $v = ConvertTo-Number $HtOffset;    if ($v -gt 0xFFFE) { throw "HtOffset too large" };    Set-U16 0x42 $v; $changed = $true }
if ($HtEnabledValue)  { $b[$o + 0x44] = [byte](ConvertTo-Number $HtEnabledValue);  $changed = $true }
if ($HtDisabledValue) { $b[$o + 0x45] = [byte](ConvertTo-Number $HtDisabledValue); $changed = $true }
if ($CoresAllValue)   { $b[$o + 0x46] = [byte](ConvertTo-Number $CoresAllValue);   $changed = $true }
if ($Iterations) { if ($Iterations -lt 1000) { throw "Iterations must be at least 1000" }; Set-U32 0x48 $Iterations; $changed = $true }
if ($TimeoutMs)  { if ($TimeoutMs -lt 10) { throw "TimeoutMs must be at least 10" }; Set-U32 0x4C ([long]$TimeoutMs * 1000); $changed = $true }
if ($PSBoundParameters.ContainsKey('SimulateFail')) {
  $mask = 0
  foreach ($n in ($SimulateFail -split '[,\s]+' | Where-Object { $_ })) {
    $i = [int]$n; if ($i -lt 1 -or $i -gt 31) { throw "SimulateFail takes processor numbers 1-31 (0 is the BSP)" }
    $mask = $mask -bor (1 -shl $i)
  }
  Set-U32 0x50 $mask; $changed = $true
}
if ($SetupName) {
  if ($SetupName.Length -gt 15) { throw "SetupName can be at most 15 characters" }
  $nameBytes = New-Object byte[] 32
  $enc = [Text.Encoding]::Unicode.GetBytes($SetupName); [Array]::Copy($enc, 0, $nameBytes, 0, $enc.Length)
  [Array]::Copy($nameBytes, 0, $b, $o + 0x20, 32); $changed = $true
}
if ($SetupGuid) { [Array]::Copy([Guid]::Parse($SetupGuid).ToByteArray(), 0, $b, $o + 0x10, 16); $changed = $true }

# --- show ---
$flags = U32 0x0C
$g = New-Object byte[] 16; [Array]::Copy($b, $o + 0x10, $g, 0, 16)
$name = [Text.Encoding]::Unicode.GetString($b, $o + 0x20, 32).Split([char]0)[0]
function Off([int]$v) { if ($v -eq 0xFFFF) { 'not set' } else { '0x{0:X}' -f $v } }
$mask = U32 0x50
$sim = @(for ($i = 0; $i -lt 32; $i++) { if ($mask -band (1L -shl $i)) { $i } }) -join ', '

"AutoBin config at file offset 0x{0:X}" -f $o
"  Enabled          {0}" -f [bool]($flags -band 1)
"  Mode             {0}" -f $(if ($flags -band 2) { 'APPLY (writes Setup and reboots)' } else { 'report only' })
"  Test length      {0} iterations{1}" -f (U32 0x48), $(if ($flags -band 4) { ' x16 (long test)' } else { '' })
"  Timeout          {0} ms per processor" -f ((U32 0x4C) / 1000)
"  Trust core gaps  {0}" -f [bool]($flags -band 8)
"  Setup variable   {0} {{{1}}}" -f $name, ([Guid]::new($g)).ToString().ToUpper()
"  Cores offset     {0}  (All = {1})" -f (Off (U16 0x40)), $b[$o + 0x46]
"  HT offset        {0}  (on = {1}, off = {2})" -f (Off (U16 0x42)), $b[$o + 0x44], $b[$o + 0x45]
"  Simulated fails  {0}" -f $(if ($sim) { "processors $sim  (TESTING ONLY)" } else { 'none' })

if (($flags -band 2) -and ((U16 0x40) -eq 0xFFFF -or (U16 0x42) -eq 0xFFFF)) {
  Write-Host "  Note: apply mode needs both offsets. Until they're set, AutoBin only reports." -ForegroundColor Yellow
}
if ($mask -and ($flags -band 2)) {
  Write-Host "  WARNING: simulated failures + apply mode will really switch cores off. Use report mode for tests." -ForegroundColor Red
}

if ($changed) {
  if (-not $OutFile) { throw "Changes given but no -OutFile. The input file is never modified." }
  [IO.File]::WriteAllBytes($OutFile, $b)
  Write-Host "Saved $OutFile" -ForegroundColor Green
}
