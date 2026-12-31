<#
.SYNOPSIS
    Vitra: declare a Windows machine and apply the declaration.
.DESCRIPTION
    usage: vitra <command> [arguments] [-OverrideCore <path>]

    Deployment
      plan                   show what switch would change; changes nothing
                             + adds, ~ changes, ! stops switch, - is a note
                             exits 1 when a line starts with !
                             -Verbose adds the diff of each home file, which
                             can show a secret that a file on this host holds
      switch [-Yes]          apply packages, then modules, then home files
                             installs each missing package, upgrades none
      upgrade system [-Yes]  switch, and upgrade each package without Version or Hold
      upgrade self [-Yes]    pin the newest core on the lock's channel, plan, then switch
                             -Ref <name> follows a branch, or pins a tag; default main
                             -Rev <commit> pins one commit and keeps the channel
      lock [<name>...]       pin sources, tools and modules, by default each enabled one
                             -Rev <ref> pins a source to a commit or a tool to a release tag
                             -Version <version> pins a module to a Gallery version
      rollback [<n>] [-Yes]  switch to generation n, by default the one before the newest
                             downgrades no package without Version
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
    without a prompt. It first copies each home file that it replaces and
    that Vitra did not write, to the originals directory of the state.
    In upgrade self, it switches without a question.
    In uninstall, it deletes the state of Vitra.
    A command stops at an option that it does not use.
    -Verbose makes plan, switch and upgrade print the artifact path. A failure
    of these commands prints it too. In plan, -Verbose also lists each
    resource without a change, with =. In switch and upgrade system, it
    reaches chezmoi, which then prints the diff of each home file, and
    WinGet, which then writes more to its log files.
    A failed command prints one line, vitra: and the message, to the error
    stream, and exits with 1. With -Verbose, the script stack follows.
    A line has a color only on a terminal. NO_COLOR, CI and TERM=dumb turn
    the colors off.
    -OverrideCore runs a local core checkout instead of the pinned core.

    The vitra function of the core profile runs the machine's vitra.ps1 from
    any directory. The checkout is VITRA_DIR, else ~/.config/vitra.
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

try {
    $coreRoot = $PSScriptRoot
    $commands = @('plan', 'switch', 'upgrade', 'lock', 'status', 'checkhealth', 'packages', 'changes', 'generations', 'rollback', 'uninstall', 'build', 'version', 'help')

    foreach ($file in Get-ChildItem -LiteralPath (Join-Path $coreRoot 'lib') -Filter '*.ps1') { . $file.FullName }

    if ($Command -eq 'doctor') { throw "'doctor' was renamed to 'checkhealth'." }
    if ($commands -notcontains $Command) { throw "Unknown command '$Command'. Commands: $($commands -join ', ')." }

    # An option that a command ignores would hide a mistake.
    $optionCommands = [ordered]@{
        Yes     = @('switch', 'upgrade', 'rollback', 'uninstall')
        Json    = @('packages')
        Rev     = @('lock')
        Version = @('lock')
    }

    foreach ($option in $optionCommands.Keys) {
        if ($PSBoundParameters[$option] -and $optionCommands[$option] -notcontains $Command) {
            throw "Usage: '$Command' takes no -$option. It applies only to $($optionCommands[$option] -join ', ')."
        }
    }

    if ($Command -eq 'help') {
        Write-Output (Get-VitraHelpText $PSCommandPath)
        return
    }

    if ($Command -eq 'version') {
        Write-Output (Get-VitraCoreVersion $coreRoot)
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
            $build = Invoke-VitraBuild -CoreRoot $coreRoot -MachineRoot $machineRoot
            Write-Output $build.Path
        }
        'plan' {
            # A return value would capture the diff that chezmoi prints.
            Invoke-VitraPlan -CoreRoot $coreRoot -MachineRoot $machineRoot
            if ($script:VitraPlanConflicts -gt 0) { exit 1 }
        }
        'switch' { Invoke-VitraSwitch -CoreRoot $coreRoot -MachineRoot $machineRoot -Yes:$Yes }
        'upgrade' { Invoke-VitraSwitch -CoreRoot $coreRoot -MachineRoot $machineRoot -Update -Yes:$Yes }
        'status' { Invoke-VitraStatus -CoreRoot $coreRoot -MachineRoot $machineRoot }
        'checkhealth' { if (Invoke-VitraCheckhealth -CoreRoot $coreRoot -MachineRoot $machineRoot) { exit 1 } }
        'packages' { Invoke-VitraPackages -CoreRoot $coreRoot -MachineRoot $machineRoot -Json:$Json }
        'changes' { Invoke-VitraChanges -Names $Names }
        'uninstall' { Invoke-VitraUninstall -Yes:$Yes }
        'generations' { Invoke-VitraGenerations }
        'rollback' { Invoke-VitraRollback -Names $Names -Yes:$Yes }
        'lock' {
            $config = Resolve-VitraConfiguration -CoreRoot $coreRoot -MachineRoot $machineRoot

            Lock-VitraPins -Config $config -LockPath (Join-Path $machineRoot $script:VitraMachineLockName) `
                -LowerLockPaths @(Join-Path $coreRoot 'sources.lock.json') -Names $Names -Rev $Rev -Version $Version
        }
    }
} catch {
    # One line for the operator, not the error view of PowerShell with its
    # source line. A failure before lib/output.ps1 loads has no function yet.
    $text = "vitra: $($_.Exception.Message)"
    if ($VerbosePreference -eq 'Continue') { $text += [Environment]::NewLine + $_.ScriptStackTrace }
    if (Get-Command -Name Write-VitraError -ErrorAction SilentlyContinue) { Write-VitraError $text } else { [Console]::Error.WriteLine($text) }
    exit 1
}

# A tolerated native failure, such as a drift test, must not become the exit code.
exit 0
