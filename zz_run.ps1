$dumps = "$PWD\dumps"; New-Item -ItemType Directory $dumps -Force | Out-Null
$k = 'HKLM:\SOFTWARE\Microsoft\Windows\Windows Error Reporting\LocalDumps\Flutify.exe'
New-Item $k -Force | Out-Null
New-ItemProperty $k -Name DumpFolder -Value $dumps -PropertyType ExpandString -Force | Out-Null
New-ItemProperty $k -Name DumpType -Value 2 -PropertyType DWord -Force | Out-Null
$engine = "$(Split-Path (Split-Path (Get-Command flutter).Source))\bin\cache\artifacts\engine\windows-x64-release"
$dbg = "${env:ProgramFiles(x86)}\Windows Kits\10\Debuggers\x64"
$exe = "$PWD\build\windows\x64\runner\Release\Flutify.exe"
$env:ZZ_SPLIT = '1'; $env:ZZ_ROUNDS = '15'
$old = $env:ZZ_OLD
$runs = @(
  @{n='liquid'; g='liquid'; p='0'; heap=$false},
  @{n='hyper-player'; g='hyper'; p='1'; heap=$false},
  @{n='liquid-heap'; g='liquid'; p='1'; heap=$true},
  @{n='hyper-heap'; g='hyper'; p='0'; heap=$true}
)
foreach ($r in $runs) {
  $log = "$PWD\zz-$($r.n).log"; $env:ZZ_LOG = $log; $env:ZZ_GLASS = $r.g; $env:ZZ_PLAYER = $r.p
  if ($r.n -eq 'liquid') { $env:ZZ_SHOT = '1' } else { $env:ZZ_SHOT = '0' }
  if ($r.heap) { & "$dbg\gflags.exe" /p /enable Flutify.exe /full | Out-Null } else { & "$dbg\gflags.exe" /p /disable Flutify.exe | Out-Null }
  $p = Start-Process $exe -ArgumentList '--mock' -PassThru; $null = $p.Handle
  $ok = $p.WaitForExit(170000)
  "=== run $($r.n) finished=$ok exit=$('0x{0:X8}' -f $p.ExitCode)"
  if (-not $ok) { Stop-Process -Id $p.Id -Force }
  Get-Content $log -ErrorAction SilentlyContinue
}
Get-WinEvent -FilterHashtable @{LogName='Application'; ProviderName='Application Error'} -ErrorAction SilentlyContinue | Select-Object -First 6 | ForEach-Object { ($_.Message -split "`n")[0..3] }
foreach ($d in Get-ChildItem $dumps) {
  "##### $($d.Name) $($d.Length)"
  & "$dbg\cdb.exe" -z $d.FullName -y "$engine;srv*C:\sym*https://msdl.microsoft.com/download/symbols" -c ".ecxr;kn 60;~*kn 40;q" 2>&1 | Select-Object -Skip 40 -First 600
}
Get-ChildItem shot-*.png | ForEach-Object { "IMG:$($_.Name):" + [Convert]::ToBase64String([IO.File]::ReadAllBytes($_.FullName)) }
