<#
.SYNOPSIS
  Runs every script against freshly generated sample images and checks the results.
  No extra modules needed. Exit code 0 = all tests passed.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\tests\run-tests.ps1
#>
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$s = Join-Path $root 'scripts'
$t = Join-Path ([IO.Path]::GetTempPath()) ("lga1150-tests-" + [Guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory $t | Out-Null
$pass = 0; $fail = 0

# Runs a script in a child PowerShell so its exit code and output can be checked
function Invoke-Script([string]$name, [string[]]$arguments) {
  $ErrorActionPreference = 'Continue'   # a script printing an error is a result to check, not a crash here
  $out = & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $s $name) @arguments 2>&1 | Out-String
  @{ Code = $LASTEXITCODE; Out = $out }
}
function Test([string]$what, [scriptblock]$check) {
  try { if (& $check) { $script:pass++; Write-Host "  PASS  $what" -ForegroundColor Green } else { throw 'check returned false' } }
  catch { $script:fail++; Write-Host "  FAIL  $what  ($($_.Exception.Message))" -ForegroundColor Red }
}

Write-Host "Building sample images in $t"
& (Join-Path $root 'samples\make-samples.ps1') -Dir $t | Out-Null
$f = { param($n) Join-Path $t $n }

Write-Host "`ncheck-image.ps1"
Test 'good.bin passes'            { (Invoke-Script check-image.ps1 @('-Path', (& $f good.bin))).Code -eq 0 }
Test 'good.CAP passes'            { (Invoke-Script check-image.ps1 @('-Path', (& $f good.CAP))).Code -eq 0 }
Test 'bad-descriptor.bin fails'   { (Invoke-Script check-image.ps1 @('-Path', (& $f bad-descriptor.bin))).Code -eq 1 }
Test 'bad-mac.bin fails'          { (Invoke-Script check-image.ps1 @('-Path', (& $f bad-mac.bin))).Code -eq 1 }
Test 'blank.bin fails'            { (Invoke-Script check-image.ps1 @('-Path', (& $f blank.bin))).Code -eq 1 }

Write-Host "`ncap-to-bin.ps1 / bin-to-cap.ps1"
Test 'CAP -> BIN gives back good.bin' {
  Invoke-Script cap-to-bin.ps1 @('-Path', (& $f good.CAP), '-OutFile', (& $f rt.bin)) | Out-Null
  (Get-FileHash (& $f rt.bin)).Hash -eq (Get-FileHash (& $f good.bin)).Hash
}
Test 'BIN -> CAP gives back good.CAP' {
  Invoke-Script bin-to-cap.ps1 @('-Bin', (& $f rt.bin), '-OriginalCap', (& $f good.CAP), '-OutFile', (& $f rt.CAP)) | Out-Null
  (Get-FileHash (& $f rt.CAP)).Hash -eq (Get-FileHash (& $f good.CAP)).Hash
}

Write-Host "`ndescriptor-info.ps1"
$d = Invoke-Script descriptor-info.ps1 @('-Path', (& $f good.bin))
Test 'decodes chip size 8 MB'      { $d.Out -match 'Chip 1 size\s+8 MB' }
Test 'decodes fast read 50 MHz'    { $d.Out -match 'Fast read\s+supported, 50 MHz' }
Test 'finds 5 regions, PDR unused' { $d.Out -match 'GbE\s+0x001000 - 0x002FFF' -and $d.Out -match 'PDR\s+unused' }
Test 'reports descriptor locked'   { $d.Out -match 'Descriptor LOCKED' }
Test 'reads 18 PCH straps'         { $d.Out -match 'PCHSTRP12' -and $d.Out -notmatch 'PCHSTRP18' }
Test 'reads VSCC JEDEC EF 40 17'   { $d.Out -match 'JEDEC ID EF 40 17' }
Test 'works on .CAP too'           { (Invoke-Script descriptor-info.ps1 @('-Path', (& $f good.CAP))).Out -match 'Descriptor LOCKED' }
Test 'rejects bad descriptor'      { (Invoke-Script descriptor-info.ps1 @('-Path', (& $f bad-descriptor.bin))).Code -eq 1 }

Write-Host "`nfv-list.ps1"
$v = Invoke-Script fv-list.ps1 @('-Path', (& $f good.bin))
Test 'good.bin: all checksums OK'     { $v.Code -eq 0 -and $v.Out -match 'all checksums OK' }
Test 'finds volume at 0x210000'       { $v.Out -match 'Volume at 0x210000, 128 KB, FFS v2, header checksum OK' }
Test 'reads driver name from UI section' { $v.Out -match 'DRIVER\s+5BE3BDF4-53CF-46A3-A6A9-73C34A6E5EE3.*OK\s+OK\s+NvmExpressDxe' }
Test 'finds microcode file'           { $v.Out -match 'RAW\s+17088572-377F-44EF-8F4E-B09FFF46A070.*Microcode' }
Test '-Find matches one GUID'         { (Invoke-Script fv-list.ps1 @('-Path', (& $f good.bin), '-Find', '5be3bdf4-53cf-46a3-a6a9-73c34a6e5ee3')).Code -eq 0 }
Test '-Find with unknown GUID fails'  { (Invoke-Script fv-list.ps1 @('-Path', (& $f good.bin), '-Find', '00000000-0000-0000-0000-000000000001')).Code -eq 1 }
$vb = Invoke-Script fv-list.ps1 @('-Path', (& $f bad-fv.bin))
Test 'bad-fv.bin: data checksum BAD'  { $vb.Code -eq 1 -and $vb.Out -match 'OK\s+BAD\s+NvmExpressDxe' }
Test 'blank.bin: no volumes'          { (Invoke-Script fv-list.ps1 @('-Path', (& $f blank.bin))).Code -eq 1 }

Write-Host "`nmicrocode-info.ps1"
$m = Invoke-Script microcode-info.ps1 @('-Path', (Join-Path $root 'microcode\06-3c-03'))
Test '06-3c-03: rev 0x28, checksum OK' { $m.Out -match '306C3\s+0x32\s+0x28\s+2019-11-12\s+23552\s+OK' }
$m = Invoke-Script microcode-info.ps1 @('-Path', (Join-Path $root 'microcode\06-47-01'))
Test '06-47-01: rev 0x22, checksum OK' { $m.Out -match '40671\s+0x22\s+0x22\s+2019-11-12\s+14336\s+OK' }
Test 'finds the microcode inside good.bin' { (Invoke-Script microcode-info.ps1 @('-Path', (& $f good.bin))).Out -match '306C3.*OK' }
Test 'blank.bin: no microcode'         { (Invoke-Script microcode-info.ps1 @('-Path', (& $f blank.bin))).Code -eq 1 }

Write-Host "`nset-mac.ps1"
Test 'fixes bad-mac.bin, check-image then passes' {
  Invoke-Script set-mac.ps1 @('-Path', (& $f bad-mac.bin), '-Mac', '10:BF:48:AA:BB:CC', '-OutFile', (& $f mac.bin)) | Out-Null
  $r = Invoke-Script check-image.ps1 @('-Path', (& $f mac.bin)); $r.Code -eq 0 -and $r.Out -match '10:BF:48:AA:BB:CC'
}
Test 'leaves everything outside the GbE bank unchanged' {
  $a = [IO.File]::ReadAllBytes((& $f bad-mac.bin)); $c = [IO.File]::ReadAllBytes((& $f mac.bin)); $diff = 0
  for ($i = 0; $i -lt $a.Length; $i++) { if ($a[$i] -ne $c[$i] -and ($i -lt 0x1000 -or $i -ge 0x1080)) { $diff++ } }
  $diff -eq 0
}
Test 'rejects a multicast MAC' { (Invoke-Script set-mac.ps1 @('-Path', (& $f good.bin), '-Mac', '11:22:33:44:55:66', '-OutFile', (& $f x.bin))).Code -ne 0 }

Write-Host "`nautobin-config.ps1 / make-ffs.ps1 / autobin-log.ps1"
# A fake x64 EFI driver: just enough PE header for make-ffs, plus the AUTOBIN1 block with the
# same defaults as mAutoBinConfig in firmware/AutoBinPkg/AutoBin/AutoBin.c.
function New-FakeEfi([int]$subsystem) {
  $p = New-Object byte[] 0x400
  $p[0] = 0x4D; $p[1] = 0x5A; $p[0x3C] = 0x80
  [Array]::Copy([byte[]](0x50, 0x45, 0, 0, 0x64, 0x86), 0, $p, 0x80, 6)          # 'PE\0\0', machine x64
  $p[0x80 + 24] = 0x0B; $p[0x80 + 25] = 0x02                                    # PE32+
  $p[0x80 + 24 + 68] = $subsystem
  $c = 0x200
  [Array]::Copy([Text.Encoding]::ASCII.GetBytes('AUTOBIN1'), 0, $p, $c, 8)
  $p[$c + 8] = 1; $p[$c + 0x0C] = 1
  [Array]::Copy([Guid]::Parse('EC87D643-EBA4-4BB5-A1E5-3F3E36B20DA9').ToByteArray(), 0, $p, $c + 0x10, 16)
  $n = [Text.Encoding]::Unicode.GetBytes('Setup'); [Array]::Copy($n, 0, $p, $c + 0x20, $n.Length)
  $p[$c + 0x40] = 0xFF; $p[$c + 0x41] = 0xFF; $p[$c + 0x42] = 0xFF; $p[$c + 0x43] = 0xFF; $p[$c + 0x44] = 1
  [Array]::Copy([BitConverter]::GetBytes([uint32]2000000), 0, $p, $c + 0x48, 4)
  [Array]::Copy([BitConverter]::GetBytes([uint32]1000000), 0, $p, $c + 0x4C, 4)
  , $p
}
[IO.File]::WriteAllBytes((& $f fake.efi), (New-FakeEfi 11))
$a = Invoke-Script autobin-config.ps1 @('-Path', (& $f fake.efi))
Test 'config: shows defaults (report only, no offsets)' { $a.Code -eq 0 -and $a.Out -match 'Mode\s+report only' -and $a.Out -match 'Cores offset\s+not set' -and $a.Out -match 'Setup \{EC87D643' }
$a = Invoke-Script autobin-config.ps1 @('-Path', (& $f fake.efi), '-OutFile', (& $f cfg.efi), '-CoresOffset', '0x1A3', '-HtOffset', '421', '-Apply', '-SimulateFail', '2,3')
Test 'config: patches offsets, apply flag and simulate mask' {
  $p = [IO.File]::ReadAllBytes((& $f cfg.efi))
  $a.Code -eq 0 -and [BitConverter]::ToUInt16($p, 0x240) -eq 0x1A3 -and [BitConverter]::ToUInt16($p, 0x242) -eq 421 -and
    [BitConverter]::ToUInt32($p, 0x20C) -eq 3 -and [BitConverter]::ToUInt32($p, 0x250) -eq 0xC
}
Test 'config: warns about simulate + apply' { $a.Out -match 'will really switch cores off' }
Test 'config: changes nothing outside the block' {
  $x = [IO.File]::ReadAllBytes((& $f fake.efi)); $y = [IO.File]::ReadAllBytes((& $f cfg.efi)); $d = 0
  for ($i = 0; $i -lt $x.Length; $i++) { if ($x[$i] -ne $y[$i] -and ($i -lt 0x200 -or $i -ge 0x254)) { $d++ } }; $d -eq 0
}
Test 'config: refuses a non-PE file'      { (Invoke-Script autobin-config.ps1 @('-Path', (& $f good.bin))).Code -ne 0 }
Test 'config: refuses changes without -OutFile' { (Invoke-Script autobin-config.ps1 @('-Path', (& $f fake.efi), '-Apply')).Code -ne 0 }

$m = Invoke-Script make-ffs.ps1 @('-Path', (& $f cfg.efi), '-OutFile', (& $f autobin.ffs))
Test 'make-ffs: builds a DRIVER file with DEPEX, PE32 and UI' {
  $q = [IO.File]::ReadAllBytes((& $f autobin.ffs))
  $m.Code -eq 0 -and $q[0x12] -eq 0x07 -and $q[0x1B] -eq 0x13 -and $q[0x1C] -eq 0x02 -and $q[0x1C + 17] -eq 0x02 -and
    $q[0x1C + 34] -eq 0x03 -and $q[0x1C + 35] -eq 0x02 -and $q[0x1C + 52] -eq 0x03 -and $q[0x1C + 53] -eq 0x08
}
Test 'make-ffs: inserted into good.bin, fv-list shows it with both checksums OK' {
  $img = [IO.File]::ReadAllBytes((& $f good.bin)); $q = [IO.File]::ReadAllBytes((& $f autobin.ffs))
  $at = 0x210048
  while ($true) { $free = $true; for ($i = 0; $i -lt 24; $i++) { if ($img[$at + $i] -ne 0xFF) { $free = $false; break } }; if ($free) { break }; $at += 8 }
  [Array]::Copy($q, 0, $img, $at, $q.Length); [IO.File]::WriteAllBytes((& $f with-autobin.bin), $img)
  $r = Invoke-Script fv-list.ps1 @('-Path', (& $f with-autobin.bin), '-Find', '50D0008A-6471-478D-8F6A-C738EB665715')
  $r.Code -eq 0 -and $r.Out -match 'DRIVER\s+50D0008A-6471-478D-8F6A-C738EB665715.*OK\s+OK\s+AutoBinDxe'
}
Test 'make-ffs: refuses -Type Application for a driver image' { (Invoke-Script make-ffs.ps1 @('-Path', (& $f cfg.efi), '-OutFile', (& $f x.ffs), '-Type', 'Application')).Code -ne 0 }
Test 'make-ffs: refuses a non-PE file' { (Invoke-Script make-ffs.ps1 @('-Path', (& $f good.bin), '-OutFile', (& $f x.ffs))).Code -ne 0 }

# A log as AutoBin would write it: 4 cores x 2 threads, core 2 thread 1 gave a wrong result,
# report mode. Expected choice: 4 cores without HT (4 threads) beats 2 cores with HT (4 threads).
$log = New-Object byte[] (16 + 8 * 8)
[Array]::Copy([BitConverter]::GetBytes([uint32]0x474C4241), 0, $log, 0, 4); $log[4] = 1; $log[6] = 8
$log[9] = 2; $log[10] = 4; $log[11] = 1; $log[12] = 4; $log[13] = 0
for ($i = 0; $i -lt 8; $i++) {
  $e = 16 + 8 * $i; $log[$e] = $i; $log[$e + 4] = [int][Math]::Floor($i / 2); $log[$e + 5] = $i % 2
  $log[$e + 6] = $(if ($i -eq 0) { 1 } elseif ($i -eq 5) { 6 } else { 0 })
}
[IO.File]::WriteAllBytes((& $f log.bin), $log)
$l = Invoke-Script autobin-log.ps1 @('-FromFile', (& $f log.bin))
Test 'log: reads entries and the bad thread'   { $l.Code -eq 0 -and $l.Out -match '5\s+2\s+1\s+WRONG result' -and $l.Out -match '8 logical processors, 1 failed' }
Test 'log: shows the chosen binning and mode'  { $l.Out -match 'Chosen:\s+4 cores, Hyper-Threading off' -and $l.Out -match 'Report mode' }
Test 'log: rejects a file that is not a log'   { (Invoke-Script autobin-log.ps1 @('-FromFile', (& $f good.bin))).Code -ne 0 }
Test 'log: live read fails with a clear message when there is no log' {
  $r = Invoke-Script autobin-log.ps1 @(); $r.Code -ne 0 -and $r.Out -match 'administrator|UEFI mode|No AutoBin log'
}

Remove-Item -Recurse -Force $t
Write-Host ("`n{0} passed, {1} failed" -f $pass, $fail) -ForegroundColor $(if ($fail) { 'Red' } else { 'Green' })
exit [int]($fail -gt 0)
