<#
.SYNOPSIS
    Declarative configuration and deployment for existing Windows machines.
.DESCRIPTION
    Commands:
      build     Evaluate the machine into an artifact and print its path.
      plan      Build, then preview package drift, module installs and home changes.
      switch    Build, then apply packages, modules and home files.
      upgrade system
                Switch, and also upgrade each package without Version or Hold.
                In switch and upgrade system, -Yes accepts the WinGet
                agreement and skips the chezmoi prompts. Other commands
                accept -Yes and ignore it.
      doctor    Report drift and conflicts. Changes nothing.
      lock      Pin sources, tools and modules: lock [<Name>...] [-Rev <ref>] [-Version <version>].
                A source takes the newest commit of its default branch, or
                -Rev. A tool takes the newest release, or the release tag
                -Rev. A module takes the newest stable Gallery version, or
                -Version. Each option needs exactly one name of its kind.
      version   Print the core version.
.EXAMPLE
    .\nacre-windows.ps1 plan -Machine ..\machines\windows
#>
# Get-Help reads no help block that follows a #Requires line.
#Requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Position = 0)]
    [ValidateSet('build', 'plan', 'switch', 'upgrade', 'doctor', 'lock', 'version', 'help')]
    [string]$Command = 'help',

    [Parameter(Position = 1, ValueFromRemainingArguments = $true)]
    [string[]]$Names = @(),

    # The machine directory, which holds machine.psd1. Default: the current directory.
    [string]$Machine = (Get-Location).Path,

    [switch]$Yes,
    [ValidateNotNullOrEmpty()]
    [string]$Rev,
    [ValidateNotNullOrEmpty()]
    [string]$Version
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
# PowerShell's own progress bars for web requests leave broken lines; WinGet
# draws its own progress.
$ProgressPreference = 'SilentlyContinue'

$coreRoot = $PSScriptRoot

foreach ($name in @('common', 'configuration', 'version', 'gallery', 'lock', 'build', 'modules', 'execution-policy', 'user-path', 'herdr-plugin', 'deploy', 'doctor')) {
    . (Join-Path (Join-Path $coreRoot 'lib') "$name.ps1")
}

if ($Command -eq 'help') {
    Get-Help $PSCommandPath -Detailed
    return
}

if ($Command -eq 'version') {
    Write-Output ([System.IO.File]::ReadAllText((Join-Path $coreRoot 'VERSION'))).Trim()
    return
}

$machineRoot = (Resolve-Path -LiteralPath $Machine).Path

if ($Command -eq 'upgrade' -and ($Names.Count -ne 1 -or $Names[0] -ne 'system')) {
    throw "Usage: upgrade system. The machine wrapper runs upgrade self."
}

if ($Names.Count -gt 0 -and $Command -notin @('lock', 'upgrade')) {
    throw "'$Command' takes no names: $($Names -join ' ')."
}

switch ($Command) {
    'build' {
        $build = Invoke-NwBuild -CoreRoot $coreRoot -MachineRoot $machineRoot
        Write-Output $build.Path
    }
    'plan' { Invoke-NwPlan -CoreRoot $coreRoot -MachineRoot $machineRoot }
    'switch' { Invoke-NwSwitch -CoreRoot $coreRoot -MachineRoot $machineRoot -Yes:$Yes }
    'upgrade' { Invoke-NwSwitch -CoreRoot $coreRoot -MachineRoot $machineRoot -Update -Yes:$Yes }
    'doctor' { Invoke-NwDoctor -CoreRoot $coreRoot -MachineRoot $machineRoot }
    'lock' {
        $config = Resolve-NwConfiguration -CoreRoot $coreRoot -MachineRoot $machineRoot

        Lock-NwPins -Config $config -LockPath (Join-Path $machineRoot $script:NwMachineLockName) `
            -LowerLockPaths @(Join-Path $coreRoot 'sources.lock.json') -Names $Names -Rev $Rev -Version $Version
    }
}

# A tolerated native failure, such as a drift test, must not become the exit code.
exit 0
