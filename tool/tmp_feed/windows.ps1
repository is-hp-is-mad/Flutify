# windows.ps1 <exe> (Windows PowerShell 5.1)
param($exe)
Add-Type -AssemblyName System.Runtime.WindowsRuntime
$null = [Windows.Media.Control.GlobalSystemMediaTransportControlsSessionManager, Windows.Media.Control, ContentType = WindowsRuntime]
$asTask = ([System.WindowsRuntimeSystemExtensions].GetMethods() | ? { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' })[0]
function Await($op, $type) { $t = $asTask.MakeGenericMethod($type).Invoke($null, @($op)); $null = $t.Wait(8000); $t.Result }
$p = Start-Process $exe -PassThru -RedirectStandardOutput app.log -RedirectStandardError app.err
foreach ($i in 1..60) { try { $null = Invoke-WebRequest -UseBasicParsing http://127.0.0.1:8899/state; break } catch { Start-Sleep 1 } }
function C($x) { (Invoke-WebRequest -UseBasicParsing "http://127.0.0.1:8899/$x").Content.Trim() }
$m = Await ([Windows.Media.Control.GlobalSystemMediaTransportControlsSessionManager]::RequestAsync()) ([Windows.Media.Control.GlobalSystemMediaTransportControlsSessionManager])
function S { $m.GetSessions() | select -First 1 }
function D($name) {
  "== $name"
  $s = S
  if (!$s) { "   no session"; "   app $(C state)"; return }
  $i = Await ($s.TryGetMediaPropertiesAsync()) ([Windows.Media.Control.GlobalSystemMediaTransportControlsSessionMediaProperties])
  $b = $s.GetPlaybackInfo(); $t = $s.GetTimelineProperties()
  "   $($b.PlaybackStatus) | $($i.Title) | $($i.Artist) | $($i.AlbumTitle) | pos $($t.Position.TotalSeconds) of $($t.EndTime.TotalSeconds) | next $($b.Controls.IsNextEnabled) prev $($b.Controls.IsPreviousEnabled) | cover $($i.Thumbnail -ne $null)"
  "   app $(C state)"
}
function Shot($name) {
  Add-Type -AssemblyName System.Windows.Forms, System.Drawing
  $r = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
  $bmp = New-Object System.Drawing.Bitmap $r.Width, $r.Height
  [System.Drawing.Graphics]::FromImage($bmp).CopyFromScreen(0, 0, 0, 0, $bmp.Size)
  New-Item -Force -ItemType Directory shots | Out-Null
  $bmp.Save("$pwd\shots\$name.png")
}
$bool = [bool]
$null = C main; Start-Sleep 3; D 'main song plays'; Shot main
$null = C open; Start-Sleep 5; D 'feed opened'; Shot feed
$null = Await ((S).TrySkipNextAsync()) $bool; Start-Sleep 3; D 'system next'
$null = Await ((S).TryPauseAsync()) $bool; Start-Sleep 1; D 'system pause'; Shot muted
$null = Await ((S).TryPlayAsync()) $bool; Start-Sleep 1; D 'system play'
$null = Await ((S).TryChangePlaybackPositionAsync(50000000)) $bool; Start-Sleep 1; D 'system seek to 5'
$null = C minimize; Start-Sleep 2; D 'minimized'
$null = Await ((S).TryPlayAsync()) $bool; Start-Sleep 2; D 'system play while minimized'
$null = C restore; Start-Sleep 2; D 'restored'
$null = Await ((S).TryPauseAsync()) $bool; Start-Sleep 1; D 'system pause'
$null = C close; Start-Sleep 2; D 'feed closed'; Shot closed
Get-Content app.log, app.err | Select-String -Pattern 'exception|error' | select -First 20
Stop-Process $p.Id
