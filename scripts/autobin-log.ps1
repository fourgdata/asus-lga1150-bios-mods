<#
.SYNOPSIS
  Shows what AutoBin found on the last boot: each core's test result and what it did.
  Reads the UEFI variable AutoBin {D1738362-3B76-495A-8D9F-47261B65DA27} from Windows.

.DESCRIPTION
  Needs Windows booted in UEFI mode and an admin PowerShell (reading firmware variables
  needs SeSystemEnvironmentPrivilege). -FromFile reads a saved copy instead; -Save keeps one.

  Log layout (firmware/AutoBinPkg/AutoBin/AutoBin.h, AUTOBIN_LOG):
    0x00 'ABLG'  0x04 Version  0x06 Count  0x08 ApplyCount  0x09 Action
    0x0A OldCores 0x0B OldHt 0x0C NewCores 0x0D NewHt  0x10 entries of 8 bytes:
    ProcessorId (u32), Core, Thread, Result, reserved

.EXAMPLE
  .\autobin-log.ps1
  .\autobin-log.ps1 -Save autobin-log.bin
  .\autobin-log.ps1 -FromFile autobin-log.bin
#>
param(
  [string]$FromFile,
  [string]$Save
)
$ErrorActionPreference = 'Stop'
$varName = 'AutoBin'
$varGuid = '{D1738362-3B76-495A-8D9F-47261B65DA27}'

function Read-FirmwareVariable {
  if (-not ('AutoBinFw' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class AutoBinFw {
  [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
  public static extern uint GetFirmwareEnvironmentVariableExW(string name, string guid, byte[] buffer, uint size, out uint attributes);
  [DllImport("advapi32.dll", SetLastError = true)]
  static extern bool OpenProcessToken(IntPtr process, uint access, out IntPtr token);
  [DllImport("advapi32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
  static extern bool LookupPrivilegeValueW(string system, string name, out long luid);
  [DllImport("advapi32.dll", SetLastError = true)]
  static extern bool AdjustTokenPrivileges(IntPtr token, bool disableAll, ref TokenPrivileges state, uint length, IntPtr previous, IntPtr returnLength);
  [DllImport("kernel32.dll")] static extern IntPtr GetCurrentProcess();
  [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr handle);
  [StructLayout(LayoutKind.Sequential, Pack = 4)]
  struct TokenPrivileges { public uint Count; public long Luid; public uint Attributes; }
  public static int EnablePrivilege() {
    IntPtr token;
    if (!OpenProcessToken(GetCurrentProcess(), 0x28, out token)) return Marshal.GetLastWin32Error();  // ADJUST | QUERY
    try {
      long luid;
      if (!LookupPrivilegeValueW(null, "SeSystemEnvironmentPrivilege", out luid)) return Marshal.GetLastWin32Error();
      var tp = new TokenPrivileges { Count = 1, Luid = luid, Attributes = 2 };   // SE_PRIVILEGE_ENABLED
      AdjustTokenPrivileges(token, false, ref tp, 0, IntPtr.Zero, IntPtr.Zero);
      return Marshal.GetLastWin32Error();   // 0 = enabled, 1300 = not held (not admin)
    } finally { CloseHandle(token); }
  }
}
'@
  }
  $p = [AutoBinFw]::EnablePrivilege()
  if ($p -eq 1300) { throw "Not allowed to read firmware variables. Run PowerShell as administrator." }
  $buf = New-Object byte[] 1024; $attr = 0
  $n = [AutoBinFw]::GetFirmwareEnvironmentVariableExW($varName, $varGuid, $buf, $buf.Length, [ref]$attr)
  if ($n -eq 0) {
    $e = [Runtime.InteropServices.Marshal]::GetLastWin32Error()
    switch ($e) {
      1     { throw "Windows wasn't booted in UEFI mode (legacy/CSM boot), so firmware variables can't be read." }
      203   { throw "No AutoBin log found: the driver hasn't run on this machine (or isn't installed)." }
      1314  { throw "Not allowed to read firmware variables. Run PowerShell as administrator." }
      default { throw "Reading the AutoBin variable failed (Windows error $e)." }
    }
  }
  , $buf[0..($n - 1)]
}

$b = if ($FromFile) { [IO.File]::ReadAllBytes((Resolve-Path $FromFile)) } else { Read-FirmwareVariable }
if ($Save) { [IO.File]::WriteAllBytes($Save, [byte[]]$b); Write-Host "Saved a copy to $Save" }

if ($b.Length -lt 16 -or [BitConverter]::ToUInt32($b, 0) -ne 0x474C4241) { throw "Not an AutoBin log (no 'ABLG' signature)." }
$version = [BitConverter]::ToUInt16($b, 4)
if ($version -ne 1) { throw "Log version $version is not supported by this script (expected 1)." }
$count = [BitConverter]::ToUInt16($b, 6)
if (16 + 8 * $count -gt $b.Length) { throw "Log is cut off: says $count entries, holds $([Math]::Floor(($b.Length - 16) / 8))." }

$results = 'OK', 'OK (ran AutoBin)', 'FAILED self-test', 'disabled', 'HUNG (timeout)', 'FAILED to start',
           'WRONG result', 'WRONG APIC ID', 'MISSING', 'FAILED (simulated)'
$actions = 'All processors passed. Nothing changed.',
           'Bad cores found: settings written and the system was reset to apply them.',
           'Report mode: these are the settings AutoBin would use. Nothing was changed.',
           'Core 0 is bad. No BIOS setting can bin around it.',
           'Still failing after two binning reboots. AutoBin stopped changing settings.',
           'Bad cores found, but the Setup offsets aren''t configured, so nothing was changed.',
           'Bad cores found, but the best possible setting is already active.',
           'Error: MP services or the Setup variable weren''t available.'

$rows = for ($i = 0; $i -lt $count; $i++) {
  $e = 16 + 8 * $i
  $res = $b[$e + 6]; $thr = $b[$e + 5]; $id = [BitConverter]::ToUInt32($b, $e)
  [pscustomobject]@{
    APIC   = $(if ($id -eq 0xFFFFFFFF) { '-' } else { $id })
    Core   = $b[$e + 4]
    Thread = $(if ($thr -eq 0xFF) { '-' } else { $thr })
    Result = $(if ($res -lt $results.Count) { $results[$res] } else { "code $res" })
  }
}
$rows | Format-Table -AutoSize | Out-String | Write-Host

$action = $b[9]
$bad = @($rows | Where-Object { $_.Result -notlike 'OK*' }).Count
"Tested:  {0} logical processors, {1} failed" -f @($rows | Where-Object { $_.Result -ne 'MISSING' }).Count, $bad
"Before:  {0} cores, Hyper-Threading {1}" -f $b[10], $(if ($b[11]) { 'on' } else { 'off' })
if ($action -ne 0 -and $action -ne 3 -and $action -ne 7) {
  "Chosen:  {0} cores, Hyper-Threading {1}" -f $b[12], $(if ($b[13]) { 'on' } else { 'off' })
}
"Reboots: {0} binning reboot(s) in a row" -f $b[8]
$msg = if ($action -lt $actions.Count) { $actions[$action] } else { "Unknown action code $action" }
Write-Host $msg -ForegroundColor $(if ($action -eq 0) { 'Green' } elseif ($action -in 1, 2, 6) { 'Yellow' } else { 'Red' })
