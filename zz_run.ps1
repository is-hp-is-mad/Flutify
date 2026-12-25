$dumps = "$PWD\dumps"; New-Item -ItemType Directory $dumps -Force | Out-Null
$k = 'HKLM:\SOFTWARE\Microsoft\Windows\Windows Error Reporting\LocalDumps\Flutify.exe'
New-Item $k -Force | Out-Null
New-ItemProperty $k -Name DumpFolder -Value $dumps -PropertyType ExpandString -Force | Out-Null
New-ItemProperty $k -Name DumpType -Value 2 -PropertyType DWord -Force | Out-Null
$engine = "$(Split-Path (Split-Path (Get-Command flutter).Source))\bin\cache\artifacts\engine\windows-x64-release"
dir $engine | Out-String
$cdb = "${env:ProgramFiles(x86)}\Windows Kits\10\Debuggers\x64\cdb.exe"; "cdb $(Test-Path $cdb)"
Get-CimInstance Win32_VideoController | Format-List Name, VideoModeDescription
$exe = "$PWD\build\windows\x64\runner\Release\Flutify.exe"
foreach ($run in 1..3) {
  $log = "$PWD\zz$run.log"; $env:ZZ_LOG = $log; $env:ZZ_ROUNDS = '12'
  if ($run -eq 1) { $env:ZZ_SHOT = '1' } else { $env:ZZ_SHOT = '0' }
  $p = Start-Process $exe -ArgumentList '--mock' -PassThru; $null = $p.Handle
  if ($run -eq 3) {
    # A screen reader or input method that walks the accessibility tree.
    $uia = Start-Process pwsh -ArgumentList '-NoProfile','-File',"$PWD\zz_uia.ps1","$($p.Id)" -PassThru
  }
  $ok = $p.WaitForExit(240000)
  "=== run $run finished=$ok exit=$('0x{0:X8}' -f $p.ExitCode)"
  if (-not $ok) { Stop-Process -Id $p.Id -Force }
  if ($uia) { Stop-Process -Id $uia.Id -Force -ErrorAction SilentlyContinue }
  Get-Content $log -ErrorAction SilentlyContinue
}
Get-WinEvent -FilterHashtable @{LogName='Application'; ProviderName='Application Error'} -ErrorAction SilentlyContinue | Select-Object -First 5 | ForEach-Object { $_.Message }
foreach ($d in Get-ChildItem $dumps) {
  "##### $($d.Name) $($d.Length)"
  if (Test-Path $cdb) { & $cdb -z $d.FullName -y "$engine;srv*C:\sym*https://msdl.microsoft.com/download/symbols" -c ".ecxr;kn 60;~*kn 40;q" 2>&1 | Select-Object -Last 700 }
}
Get-ChildItem shot-*.png | ForEach-Object { "IMG:$($_.Name):" + [Convert]::ToBase64String([IO.File]::ReadAllBytes($_.FullName)) }
