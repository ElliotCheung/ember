#Requires -Version 7.0
<#
Builds Ember's setup, dist\setup\Ember-<version>-setup.exe, from a built
app, and with -Install runs it: the one command that updates the installed
copy.

    pwsh -File tool/installer.ps1             # from the built app
    pwsh -File tool/installer.ps1 -Install    # and update the installed copy

-Version    the version to give it (default: the one in pubspec.yaml)
-Source     the folder with ember.exe in it (default: what tool/build.ps1
            leaves, build\windows\x64\runner\Release)
-OutputDir  where the setup goes (default: dist\setup)
-Iscc       ISCC.exe of Inno Setup 6, when it is not found by itself
-Install    after building, run the setup silently
            (/VERYSILENT /SUPPRESSMSGBOXES /NORESTART). Ember is installed
            for the whole computer, so Windows asks for an administrator
            unless this is already run as one.
#>
param(
    [string]$Version,
    [string]$Source,
    [string]$OutputDir,
    [string]$Iscc,
    [switch]$Install
)

$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent

if (!$Version) {
    $line = Select-String -LiteralPath (Join-Path $root 'pubspec.yaml') -Pattern '^version:\s*([0-9]+\.[0-9]+\.[0-9]+)'
    if (!$line) { throw 'pubspec.yaml names no version.' }
    $Version = $line.Matches[0].Groups[1].Value
}

if (!$Source) { $Source = Join-Path $root 'build\windows\x64\runner\Release' }
if (!(Test-Path -LiteralPath $Source)) {
    throw "No built app at $Source. Run tool/build.ps1 first, or pass -Source."
}
$Source = (Resolve-Path -LiteralPath $Source).Path
foreach ($needed in 'ember.exe', 'ember_hw.dll', 'flutter_windows.dll', 'data\app.so') {
    if (!(Test-Path -LiteralPath (Join-Path $Source $needed))) {
        throw "Not a built Ember: $needed is missing from $Source"
    }
}

if (!$OutputDir) { $OutputDir = Join-Path $root 'dist\setup' }
$OutputDir = [IO.Path]::GetFullPath($OutputDir)

if (!$Iscc) {
    $command = Get-Command ISCC.exe -ErrorAction SilentlyContinue
    $Iscc = @(
        $(if ($command) { $command.Source }),
        (Join-Path $env:LOCALAPPDATA 'Programs\Inno Setup 6\ISCC.exe'),
        (Join-Path ${env:ProgramFiles(x86)} 'Inno Setup 6\ISCC.exe'),
        (Join-Path $env:ProgramFiles 'Inno Setup 6\ISCC.exe')
    ) | Where-Object { $_ -and (Test-Path -LiteralPath $_ -PathType Leaf) } | Select-Object -First 1
}
if (!$Iscc -or !(Test-Path -LiteralPath $Iscc -PathType Leaf)) {
    throw 'Inno Setup 6 was not found. Install it (winget install JRSoftware.InnoSetup), or pass -Iscc <path to ISCC.exe>.'
}

& $Iscc /Q "/DAppVersion=$Version" "/DSourceDir=$Source" "/DOutputDir=$OutputDir" (Join-Path $root 'installer\ember.iss')
if ($LASTEXITCODE -ne 0) { throw 'The installer did not compile.' }

$setup = Get-Item -LiteralPath (Join-Path $OutputDir "Ember-$Version-setup.exe")
Write-Output "Setup: $($setup.FullName)"
Write-Output "SHA-256: $((Get-FileHash -LiteralPath $setup.FullName -Algorithm SHA256).Hash)"
Write-Output "Built from: $Source"

if ($Install) {
    $log = Join-Path ([IO.Path]::GetTempPath()) "ember-setup-$PID.log"
    $arguments = @('/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', "/LOG=`"$log`"")
    $elevated = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator)
    try {
        # Setup needs an administrator. Asked for here, so that this script
        # can wait for it and read how it ended.
        $run = if ($elevated) {
            Start-Process -FilePath $setup.FullName -Wait -PassThru -ArgumentList $arguments
        } else {
            Start-Process -FilePath $setup.FullName -Wait -PassThru -ArgumentList $arguments -Verb RunAs
        }
    } catch {
        throw "Not installed. Windows did not start the setup as administrator: $($_.Exception.Message)"
    }
    if ($run.ExitCode -ne 0) {
        if (Test-Path -LiteralPath $log) { Get-Content -LiteralPath $log -Tail 30 }
        # Setup's own codes: these are the ones a person can do something about.
        $why = switch ($run.ExitCode) {
            1 { 'Ember or its desktop widget is open. Close them and run this again.' }
            { $_ -in 7, 8 } { 'Ember, its desktop widget or the USB screen''s program could not be closed. Close Ember (and switch the USB screen off in it), then run this again.' }
            default { "Setup ended with code $($run.ExitCode)." }
        }
        throw "Not installed. $why"
    }
    Remove-Item -LiteralPath $log -ErrorAction SilentlyContinue
    Write-Output "Installed Ember $Version. The USB screen's program, if it was running, starts again when Ember is next opened."
}
