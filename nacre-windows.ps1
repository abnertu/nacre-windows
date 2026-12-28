<#
.SYNOPSIS
    nacre-windows: declare a Windows machine and converge it.
.DESCRIPTION
    usage: nacre <command> [arguments] [-OverrideCore <path>]

    Deployment
      plan                   show what switch would change; changes nothing
      switch [-Yes]          converge packages, then modules, then home files
                             installs each missing package, upgrades none
      upgrade system [-Yes]  switch, and upgrade each package without Version or Hold
      upgrade self [-Yes]    pin the newest core on the lock's channel, plan, then switch
                             -Ref <branch> follows a branch, -Release the newest release
                             -Rev <commit> pins one commit and keeps the channel
      lock [<name>...]       pin sources, tools and modules, by default each enabled one
                             -Rev <ref> pins a source to a commit or a tool to a release tag
                             -Version <version> pins a module to a Gallery version
      rollback [<n>] [-Yes]  switch to generation n, by default the one before the newest
                             downgrades no package without Version, removes no file
      uninstall [-Yes]       stop managing this host; keeps packages and home files
                             without -Yes, only show what goes and what stays

    Inspection
      status                 checkout, core, last switch and pending work
      checkhealth            report problems that need attention; changes nothing
                             exits 1 when a line starts with warn
      packages [-Json]       list declared and unmanaged packages; changes nothing
                             -Json prints the list as one JSON object
      changes [<time>]       package changes of the last run that made one, or since a time
      generations            list the completed switches; * marks the newest

    Source
      build                  evaluate the machine and print the artifact path
      version                print the core version
      help                   print this text

    -Yes accepts the WinGet configuration agreement and applies home files
    without a prompt. In upgrade self, it switches without a question.
    In uninstall, it deletes the state of nacre-windows.
    A command stops at an option that it does not use.
    -OverrideCore runs a local core checkout instead of the pinned core.

    The nacre function of the core profile runs the machine's nacre.ps1 from
    any directory. The checkout is NACRE_DIR, else ~/.config/nacre.
#>

# Windows PowerShell and PowerShell 7 read a help block only when it comes
# before this line, and a blank line keeps this comment out of the block.
#Requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Position = 0)]
    [string]$Command = 'help',

    [Parameter(Position = 1, ValueFromRemainingArguments = $true)]
    [string[]]$Names = @(),

    # The machine directory, which holds machine.psd1. Default: the current directory.
    [string]$Machine = (Get-Location).Path,

    [switch]$Yes,
    [switch]$Json,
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
$commands = @('plan', 'switch', 'upgrade', 'lock', 'status', 'checkhealth', 'packages', 'changes', 'generations', 'rollback', 'uninstall', 'build', 'version', 'help')

foreach ($file in Get-ChildItem -LiteralPath (Join-Path $coreRoot 'lib') -Filter '*.ps1') { . $file.FullName }

if ($Command -eq 'doctor') { throw "'doctor' was renamed to 'checkhealth'." }
if ($commands -notcontains $Command) { throw "Unknown command '$Command'. Commands: $($commands -join ', ')." }

# An option that a command ignores would hide a mistake. plan takes -Yes without
# an effect, because the machine wrappers before 0.2.0 pass it in upgrade self.
$optionCommands = [ordered]@{
    Yes     = @('switch', 'upgrade', 'rollback', 'uninstall', 'plan')
    Json    = @('packages')
    Rev     = @('lock')
    Version = @('lock')
}

foreach ($option in $optionCommands.Keys) {
    if ($PSBoundParameters[$option] -and $optionCommands[$option] -notcontains $Command) {
        $users = @($optionCommands[$option] | Where-Object { $_ -ne 'plan' }) -join ', '
        throw "Usage: '$Command' takes no -$option. It applies only to $users."
    }
}

if ($Command -eq 'help') {
    Write-Output (Get-NwHelpText $PSCommandPath)
    return
}

if ($Command -eq 'version') {
    Write-Output (Get-NwCoreVersion $coreRoot)
    return
}

$machineRoot = (Resolve-Path -LiteralPath $Machine).Path

if ($Command -eq 'upgrade' -and ($Names.Count -ne 1 -or $Names[0] -ne 'system')) {
    throw "Usage: upgrade system. The machine wrapper runs upgrade self."
}

if ($Names.Count -gt 0 -and $Command -notin @('lock', 'upgrade', 'rollback', 'changes')) {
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
    'status' { Invoke-NwStatus -CoreRoot $coreRoot -MachineRoot $machineRoot }
    'checkhealth' { if (Invoke-NwCheckhealth -CoreRoot $coreRoot -MachineRoot $machineRoot) { exit 1 } }
    'packages' { Invoke-NwPackages -CoreRoot $coreRoot -MachineRoot $machineRoot -Json:$Json }
    'changes' { Invoke-NwChanges -Names $Names }
    'uninstall' { Invoke-NwUninstall -Yes:$Yes }
    'generations' { Invoke-NwGenerations }
    'rollback' { Invoke-NwRollback -Names $Names -Yes:$Yes }
    'lock' {
        $config = Resolve-NwConfiguration -CoreRoot $coreRoot -MachineRoot $machineRoot

        Lock-NwPins -Config $config -LockPath (Join-Path $machineRoot $script:NwMachineLockName) `
            -LowerLockPaths @(Join-Path $coreRoot 'sources.lock.json') -Names $Names -Rev $Rev -Version $Version
    }
}

# A tolerated native failure, such as a drift test, must not become the exit code.
exit 0
