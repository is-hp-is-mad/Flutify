# Cross-compiles rust/flutify_core for HarmonyOS / OpenHarmony (OHOS) on
# Windows and copies librust_lib_flutify.so into ohos/entry/libs/<abi>/.
#
# Required environment variable:
#   OHOS_NDK_HOME  Path to the HarmonyOS / OpenHarmony native NDK directory.
#
# Usage:
#   .\tool\build_rust_ohos.ps1 [-Abi arm64-v8a|x86_64|all] [-DebugBuild]
param(
  [ValidateSet('arm64-v8a', 'x86_64', 'all')]
  [string]$Abi = 'arm64-v8a',
  [switch]$DebugBuild
)

$ErrorActionPreference = 'Stop'

$RootDir = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$CrateDir = Join-Path $RootDir 'rust\flutify_core'
$OhosLibsDir = Join-Path $RootDir 'ohos\entry\libs'

if (-not $env:OHOS_NDK_HOME) {
  throw 'OHOS_NDK_HOME is not set. Point it to the HarmonyOS native NDK directory.'
}

$LlvmBin = Join-Path $env:OHOS_NDK_HOME 'llvm\bin'
$Sysroot = Join-Path $env:OHOS_NDK_HOME 'sysroot'
if (-not (Test-Path $LlvmBin) -or -not (Test-Path $Sysroot)) {
  throw "Invalid OHOS_NDK_HOME ($env:OHOS_NDK_HOME): expected llvm\bin and sysroot."
}

$Profile = if ($DebugBuild) { 'debug' } else { 'release' }

function Build-OhosTarget {
  param([string]$TargetAbi)

  switch ($TargetAbi) {
    'arm64-v8a' {
      $RustTriple = 'aarch64-unknown-linux-ohos'
      $ClangTarget = 'aarch64-linux-ohos'
      $EnvPrefix = 'AARCH64_UNKNOWN_LINUX_OHOS'
    }
    'x86_64' {
      $RustTriple = 'x86_64-unknown-linux-ohos'
      $ClangTarget = 'x86_64-linux-ohos'
      $EnvPrefix = 'X86_64_UNKNOWN_LINUX_OHOS'
    }
  }

  $WrapperDir = Join-Path $RootDir 'build\ohos-rust-wrappers'
  New-Item -ItemType Directory -Force -Path $WrapperDir | Out-Null
  $LinkerWrapper = Join-Path $WrapperDir "$ClangTarget-clang.cmd"
  $ClangExe = Join-Path $LlvmBin 'clang.exe'
  @"
@echo off
"$ClangExe" --target=$ClangTarget --sysroot="$Sysroot" %*
"@ | Set-Content -Path $LinkerWrapper -Encoding ASCII

  Write-Host "Building rust_lib_flutify for $RustTriple ($Profile)..."
  rustup target add $RustTriple | Out-Null

  $UnderscoreTriple = $RustTriple -replace '-', '_'
  Set-Item -Path "Env:CARGO_TARGET_${EnvPrefix}_LINKER" -Value $LinkerWrapper
  Set-Item -Path "Env:CC_${UnderscoreTriple}" -Value $LinkerWrapper
  Set-Item -Path "Env:AR_${UnderscoreTriple}" -Value (Join-Path $LlvmBin 'llvm-ar.exe')
  Set-Item -Path "Env:RANLIB_${UnderscoreTriple}" -Value (Join-Path $LlvmBin 'llvm-ranlib.exe')

  Push-Location $CrateDir
  try {
    if ($DebugBuild) {
      cargo build --target $RustTriple
    } else {
      cargo build --target $RustTriple --release
    }
    if ($LASTEXITCODE -ne 0) {
      throw "cargo build failed for $RustTriple"
    }
  } finally {
    Pop-Location
  }

  $OutDir = Join-Path $OhosLibsDir $TargetAbi
  New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
  $BuiltSo = Join-Path $CrateDir "target\$RustTriple\$Profile\librust_lib_flutify.so"
  Copy-Item -Path $BuiltSo -Destination (Join-Path $OutDir 'librust_lib_flutify.so') -Force
  Write-Host "Installed $(Join-Path $OutDir 'librust_lib_flutify.so')"
}

if ($Abi -eq 'all') {
  Build-OhosTarget 'arm64-v8a'
  Build-OhosTarget 'x86_64'
} else {
  Build-OhosTarget $Abi
}
