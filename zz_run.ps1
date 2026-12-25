$dumps = "$PWD\dumps"; New-Item -ItemType Directory $dumps -Force | Out-Null
$k = 'HKLM:\SOFTWARE\Microsoft\Windows\Windows Error Reporting\LocalDumps\Flutify.exe'
New-Item $k -Force | Out-Null
New-ItemProperty $k -Name DumpFolder -Value $dumps -PropertyType ExpandString -Force | Out-Null
New-ItemProperty $k -Name DumpType -Value 2 -PropertyType DWord -Force | Out-Null
$exe = "$PWD\build\windows\x64\runner\Release\Flutify.exe"
$dbg = "${env:ProgramFiles(x86)}\Windows Kits\10\Debuggers\x64"
foreach ($r in @(@{n='plain'; k='8'; heap=$false}, @{n='heap'; k='4'; heap=$true})) {
  $out = "$PWD\e2e-$($r.n)"; New-Item -ItemType Directory $out -Force | Out-Null
  $env:ZZ_REPEAT = $r.k
  if ($r.heap) { & "$dbg\gflags.exe" /p /enable Flutify.exe /full | Out-Null }
  $p = Start-Process $exe -ArgumentList '--mock', "--self-test-e2e=$out" -PassThru; $null = $p.Handle
  $ok = $p.WaitForExit(330000)
  "=== $($r.n) finished=$ok exit=$('0x{0:X8}' -f $p.ExitCode)"
  if (-not $ok) { Stop-Process -Id $p.Id -Force; Start-Sleep 2; "after killing the app: $(@(Get-Process Flutify -ErrorAction SilentlyContinue).Count) left" }
  Get-Content "$out\report.json" -ErrorAction SilentlyContinue | Select-String 'name|passed|detail|error'
}
"dumps: $(@(Get-ChildItem $dumps).Count)"
# The app dies while the lyrics are on: their window has to go too.
$env:ZZ_REPEAT = '8'
& "$dbg\gflags.exe" /p /disable Flutify.exe | Out-Null
$p = Start-Process $exe -ArgumentList '--mock', "--self-test-e2e=$PWD\e2e-kill" -PassThru
$n = 0; while (@(Get-Process Flutify -ErrorAction SilentlyContinue).Count -lt 2 -and $n -lt 600) { Start-Sleep -Milliseconds 200; $n++ }
"running: $(@(Get-Process Flutify -ErrorAction SilentlyContinue).Count)"
Stop-Process -Id $p.Id -Force; Start-Sleep 2
"left after the app died: $(@(Get-Process Flutify -ErrorAction SilentlyContinue).Count)"
