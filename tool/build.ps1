#Requires -Version 7.0
# Checks, tests and builds Ember: build\windows\x64\runner\Release\ember.exe.
# With -Installer it then builds the setup, dist\setup\Ember-<version>-setup.exe
# (tool/installer.ps1; it needs Inno Setup 6).
#
#     pwsh -File tool/build.ps1                # format check, analyze, test, build
#     pwsh -File tool/build.ps1 -Installer     # and the setup
#     pwsh -File tool/build.ps1 -SkipTests     # no tests (format and analyze still run)
#
# The tests run against a pretend NUC; nothing here touches this computer's
# firmware, fans or lights.
param(
    [string]$Flutter,
    [switch]$SkipTests,
    [switch]$Installer
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot

if (!$Flutter) {
    # Where tool/bootstrap_flutter.ps1 puts the pinned SDK, then the SDK the
    # sibling apps share on a machine that builds them all, then PATH.
    $Flutter = @(
        (Join-Path $env:LOCALAPPDATA 'EmberDev\flutter\bin\flutter.bat'),
        (Join-Path $env:LOCALAPPDATA 'MusicTagReviewDev\flutter\bin\flutter.bat')
    ) | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    if (!$Flutter) {
        $command = Get-Command flutter -ErrorAction SilentlyContinue
        if (!$command) { throw 'Flutter not found. Run tool/bootstrap_flutter.ps1, or pass -Flutter <flutter.bat>.' }
        $Flutter = $command.Source
    }
}
if (!(Test-Path -LiteralPath $Flutter)) { throw "No Flutter at $Flutter." }
$Dart = Join-Path (Split-Path $Flutter) 'dart.bat'
# The SDK can be a git checkout owned by another account; trust it for this
# process only (no global git config change).
$env:GIT_CONFIG_COUNT = '1'
$env:GIT_CONFIG_KEY_0 = 'safe.directory'
$env:GIT_CONFIG_VALUE_0 = '*'
$env:FLUTTER_SUPPRESS_ANALYTICS = 'true'
$env:DART_SUPPRESS_ANALYTICS = 'true'

function Invoke-Step([string]$What, [scriptblock]$Command) {
    & $Command | Out-Host
    if ($LASTEXITCODE) { throw "$What failed." }
}

$built = Join-Path $root 'build\windows\x64\runner\Release'
Push-Location $root
try {
    Invoke-Step 'pub get (pubspec.lock and pubspec.yaml disagree, or a package could not be fetched)' {
        & $Flutter pub get --enforce-lockfile
    }
    Invoke-Step 'Format check (run dart format lib test tool)' {
        & $Dart format --output=none --set-exit-if-changed lib test tool
    }
    Invoke-Step 'flutter analyze' { & $Flutter analyze }
    if (!$SkipTests) { Invoke-Step 'Tests' { & $Flutter test --no-pub } }
    Invoke-Step 'Build' { & $Flutter build windows --release --no-pub }
    Write-Host "Built $built\ember.exe"
} finally {
    Pop-Location
}

if ($Installer) { & (Join-Path $PSScriptRoot 'installer.ps1') -Source $built }
