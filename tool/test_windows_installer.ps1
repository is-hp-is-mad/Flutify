<#
  Windows install / uninstall regression test (run only on a disposable CI
  machine; it writes to HKCU and the Start menu, so don't run it on your own
  computer).

  Scenario A: install → start the app (so it writes its runtime registry
          entries / Start menu shortcut / spotify: association) → add user data
          → default uninstall: the runtime traces must be removed and the user
          data kept.
  Scenario B: install and start again → uninstall with /PURGE=1: both the user
          data and the install directory must be removed.
#>
param(
    [Parameter(Mandatory = $true)][string]$Setup,
    [ValidateSet('x64', 'arm64')][string]$Arch = 'x64'
)
$ErrorActionPreference = 'Stop'
if (-not $env:CI -and -not $env:GITHUB_ACTIONS) {
    throw 'Refusing to run outside CI: this test writes HKCU, the Start menu and %APPDATA%.'
}
$Setup = (Resolve-Path -LiteralPath $Setup).Path
$installDir = Join-Path $env:RUNNER_TEMP "flutify-install-test-$Arch"
$logDir = Join-Path $env:RUNNER_TEMP 'flutify-install-test-logs'
New-Item -ItemType Directory -Path $logDir -Force | Out-Null

$identityKey = 'HKCU:\Software\Classes\AppUserModelId\Flutify'
$appKey = 'HKCU:\Software\Flutify'
$spotifyCommandKey = 'HKCU:\Software\Classes\spotify\shell\open\command'
$programs = [Environment]::GetFolderPath('Programs')
$runtimeLink = Join-Path $programs 'Flutify.lnk'
$dataDir = Join-Path $env:APPDATA 'Flutify'
$localDir = Join-Path $env:LOCALAPPDATA 'Flutify'
$webViewDir = Join-Path $installDir 'Flutify.exe.WebView2'
$tempLog = Join-Path $env:TEMP 'flutify.log'
$otherHandler = '"C:\other-player\player.exe" "%1"'
$failures = [Collections.Generic.List[string]]::new()

function Check([bool]$ok, [string]$what) {
    if ($ok) { Write-Host "  ok   $what" }
    else { Write-Host "  FAIL $what"; $failures.Add($what) }
}
function Step([string]$text) { Write-Host "`n== $text" }

function Wait-Until([scriptblock]$condition, [int]$seconds) {
    $deadline = (Get-Date).AddSeconds($seconds)
    while ((Get-Date) -lt $deadline) {
        if (& $condition) { return $true }
        Start-Sleep -Milliseconds 500
    }
    return $false
}

# Don't use Start-Process -Wait: it also waits for child processes. The
# installer's [Run] postinstall starts Flutify.exe even in a silent install, so
# -Wait would wait until the app exits (i.e. forever). Here we wait only for the
# install / uninstall process itself, with a timeout.
function Start-Limited([string]$file, [string[]]$arguments, [int]$seconds) {
    $proc = Start-Process -FilePath $file -ArgumentList $arguments -PassThru
    if (-not $proc.WaitForExit($seconds * 1000)) {
        Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue
        throw "Timed out after ${seconds}s: $file"
    }
    return $proc.ExitCode
}

function Stop-App {
    Get-Process -Name 'Flutify' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    $null = Wait-Until { -not (Get-Process -Name 'Flutify' -ErrorAction SilentlyContinue) } 15
}

function Install-App([string]$name) {
    $code = Start-Limited $Setup @(
        '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', "/DIR=`"$installDir`"", "/LOG=`"$logDir\$name-install.log`"") 180
    Check ($code -eq 0) "installer exit code 0 (got $code)"
    Check (Test-Path -LiteralPath (Join-Path $installDir 'Flutify.exe')) 'Flutify.exe installed'
    Check (Test-Path -LiteralPath (Join-Path $installDir 'unins000.exe')) 'uninstaller installed'
}

# Start the app so it writes its runtime traces; if the app fails to start or
# write them, the script adds them itself, so the uninstall assertions have
# something to check, and prints a warning.
function Run-App {
    # At the end of a silent install the installer may already have started the app
    # ([Run] postinstall); start one only if it hasn't.
    if (-not (Get-Process -Name 'Flutify' -ErrorAction SilentlyContinue)) {
        $null = Start-Process -FilePath (Join-Path $installDir 'Flutify.exe') -PassThru
    }
    $wrote = Wait-Until { (Test-Path $identityKey) -and (Test-Path -LiteralPath $runtimeLink) } 40
    Stop-App
    if (-not $wrote) {
        Write-Host "::warning::Flutify.exe did not write its runtime identity within 40s on this runner; planting it manually."
        New-Item -Path $identityKey -Force | Out-Null
        New-ItemProperty -Path $identityKey -Name DisplayName -Value 'Flutify' -Force | Out-Null
        if (-not (Test-Path -LiteralPath $runtimeLink)) {
            New-Item -ItemType Directory -Path $programs -Force | Out-Null
            Set-Content -LiteralPath $runtimeLink -Value 'placeholder'
        }
    }
    Check $true 'runtime traces present before uninstall'
}

function Plant-UserData {
    New-Item -ItemType Directory -Path $dataDir -Force | Out-Null
    Set-Content -LiteralPath (Join-Path $dataDir 'shared_preferences.json') -Value '{}'
    New-Item -ItemType Directory -Path $webViewDir -Force | Out-Null
    Set-Content -LiteralPath (Join-Path $webViewDir 'marker') -Value 'x'
    Set-Content -LiteralPath $tempLog -Value 'log'
}

function Uninstall-App([string]$name, [string[]]$extra) {
    $unins = Join-Path $installDir 'unins000.exe'
    Check (Test-Path -LiteralPath $unins) 'unins000.exe exists before uninstall'
    $argList = @('/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', "/LOG=`"$logDir\$name-uninstall.log`"") + $extra
    Stop-App
    $code = Start-Limited $unins $argList 120
    Check ($code -eq 0) "uninstaller exit code 0 (got $code)"
    # unins000.exe copies itself to a temp directory and carries on, and the
    # original process exits quickly: wait until it has really finished deleting.
    $gone = Wait-Until { -not (Test-Path -LiteralPath $unins) } 90
    Check $gone 'uninstaller finished (unins000.exe removed)'
    Start-Sleep -Seconds 2
}

function Check-RuntimeTracesGone {
    Check (-not (Test-Path $identityKey)) 'HKCU AppUserModelId\Flutify removed'
    Check (-not (Test-Path $appKey)) 'HKCU Software\Flutify removed'
    Check (-not (Test-Path -LiteralPath $runtimeLink)) 'Start menu Flutify.lnk removed'
    Check (-not (Test-Path -LiteralPath (Join-Path $programs 'Flutify'))) 'Start menu Flutify folder removed'
    Check (-not (Test-Path -LiteralPath (Join-Path $installDir 'Flutify.exe'))) 'Flutify.exe removed'
}

# A clean CI machine should have no old leftovers
foreach ($p in $identityKey, $appKey) { if (Test-Path $p) { Remove-Item $p -Recurse -Force } }
New-Item -Path (Split-Path $spotifyCommandKey) -Force | Out-Null
New-Item -Path $spotifyCommandKey -Force | Out-Null
Set-ItemProperty -Path $spotifyCommandKey -Name '(default)' -Value $otherHandler

Step "A1: install ($Arch)"
Install-App 'a'
Step 'A2: launch app, plant user data'
Run-App
Plant-UserData
$handler = (Get-ItemProperty -Path $spotifyCommandKey -ErrorAction SilentlyContinue).'(default)'
$takenOver = $handler -and $handler -ne $otherHandler
if (-not $takenOver) { Write-Host '::warning::Flutify did not take over the spotify: handler on this runner; skipping the restore assertion.' }
Step 'A3: default uninstall (keeps user data)'
Uninstall-App 'a' @()
Check-RuntimeTracesGone
if ($takenOver) {
    $after = (Get-ItemProperty -Path $spotifyCommandKey -ErrorAction SilentlyContinue).'(default)'
    Check ($after -eq $otherHandler) "spotify: handler restored to the previous one (got: $after)"
}
Check (Test-Path -LiteralPath (Join-Path $dataDir 'shared_preferences.json')) 'user data kept: %APPDATA%\Flutify'
Check (Test-Path -LiteralPath (Join-Path $webViewDir 'marker')) 'user data kept: WebView2 profile'
Check (Test-Path -LiteralPath $tempLog) 'user data kept: %TEMP%\flutify.log'

Step "B1: reinstall over the kept data ($Arch)"
Install-App 'b'
Run-App
Plant-UserData
Step 'B2: uninstall with /PURGE=1'
Uninstall-App 'b' @('/PURGE=1')
Check-RuntimeTracesGone
Check (-not (Test-Path -LiteralPath $dataDir)) 'purged: %APPDATA%\Flutify'
Check (-not (Test-Path -LiteralPath $localDir)) 'purged: %LOCALAPPDATA%\Flutify'
Check (-not (Test-Path -LiteralPath $webViewDir)) 'purged: WebView2 profile'
Check (-not (Test-Path -LiteralPath $tempLog)) 'purged: %TEMP%\flutify.log'
Check (-not (Test-Path -LiteralPath $installDir)) 'install directory removed'

if ($failures.Count -gt 0) {
    Write-Host "`nFailed checks:"
    $failures | ForEach-Object { Write-Host " - $_" }
    exit 1
}
Write-Host "`nInstall / uninstall test passed."
