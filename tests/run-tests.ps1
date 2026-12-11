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

Remove-Item -Recurse -Force $t
Write-Host ("`n{0} passed, {1} failed" -f $pass, $fail) -ForegroundColor $(if ($fail) { 'Red' } else { 'Green' })
exit [int]($fail -gt 0)
