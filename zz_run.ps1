$dumps = "$PWD\dumps"; New-Item -ItemType Directory $dumps -Force | Out-Null
$k = 'HKLM:\SOFTWARE\Microsoft\Windows\Windows Error Reporting\LocalDumps\Flutify.exe'
New-Item $k -Force | Out-Null
New-ItemProperty $k -Name DumpFolder -Value $dumps -PropertyType ExpandString -Force | Out-Null
New-ItemProperty $k -Name DumpType -Value 2 -PropertyType DWord -Force | Out-Null
$exe = "$PWD\build\windows\x64\runner\Release\Flutify.exe"
$out = "$PWD\e2e"; New-Item -ItemType Directory $out -Force | Out-Null
$p = Start-Process $exe -ArgumentList '--mock', "--self-test-e2e=$out" -PassThru; $null = $p.Handle
$n = 0; $most = 0
while (-not $p.WaitForExit(700) -and $n -lt 330) {
  $n++
  $c = @(Get-Process Flutify -ErrorAction SilentlyContinue).Count; if ($c -gt $most) { $most = $c }
  if ($c -gt 1 -and $script:shots -lt 6) { $script:shots++; & "$PWD\zz_shot.ps1" "p$n" }
}
"exit=$('0x{0:X8}' -f $p.ExitCode) most processes at once=$most"
Start-Sleep 1
"left over: $(@(Get-Process Flutify -ErrorAction SilentlyContinue).Count)"
Get-Content "$out\report.json" -ErrorAction SilentlyContinue | Select-Object -First 200
# The app dies: the lyrics window has to go too.
$log = Get-ChildItem $dumps; "dumps: $($log.Count)"
Get-WinEvent -FilterHashtable @{LogName='Application'; ProviderName='Application Error'} -ErrorAction SilentlyContinue | Select-Object -First 6 | ForEach-Object { ($_.Message -split "`n")[0..3] }
Get-ChildItem shot-*.png | ForEach-Object { "IMG:$($_.Name):" + [Convert]::ToBase64String([IO.File]::ReadAllBytes($_.FullName)) }
