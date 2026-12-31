<#
.SYNOPSIS
    Spike: can one UAC prompt install each package that needs elevation?
.DESCRIPTION
    Vitra gives WinGet a DSC v3 document. Today each installer that needs
    administrator rights shows its own UAC prompt. WinGet reads
    metadata.winget.securityContext: elevated on a resource, asks for
    elevation one time, and runs the marked resources in one elevated process.
    This script runs the same three packages two times, without and with the
    mark, and writes what happened to result.json beside itself or to -Out.

    Run it by hand in a terminal WITHOUT administrator rights, and stay there:
    it asks how many UAC prompts you saw, because WinGet output must not be
    captured. It installs and uninstalls the three packages, so it refuses a
    host that is not Windows Sandbox unless you pass -OnThisHost.

    Windows Sandbox may show no UAC prompt at all, because its account can run
    with full rights. The script writes the integrity level and the UAC
    settings first. If they show no limited token, Sandbox cannot answer the
    question: run the script with -OnThisHost in a virtual machine or on a
    host where the three packages may come and go.

    Delete this script when the result is in the blueprint.
#>
#Requires -Version 5.1
[CmdletBinding()]
param(
    # Two packages whose installers need administrator rights.
    [string[]]$Machine = @('7zip.7zip', 'Notepad++.Notepad++'),

    # One package that installs for the user alone.
    [string]$User = 'junegunn.fzf',

    [string]$Out = $PSScriptRoot,

    # Run on a host that is not Windows Sandbox.
    [switch]$OnThisHost
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$control = Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control'
$sandbox = $identity.User.Value.EndsWith('-504') -and [bool]$control.PSObject.Properties['ContainerType']
if (-not $sandbox -and -not $OnThisHost) { throw 'This is not Windows Sandbox. The spike installs and uninstalls packages. Pass -OnThisHost to run it here.' }

$policy = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System'
$elevated = ([Security.Principal.WindowsPrincipal]$identity).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

$result = [ordered]@{
    WinGet       = [string](& winget --version)
    Windows      = [Environment]::OSVersion.Version.ToString()
    Sandbox      = $sandbox
    # True means that this terminal has administrator rights already. Then
    # WinGet asks for no elevation, and the run answers nothing.
    Elevated     = $elevated
    EnableLUA    = $policy.EnableLUA
    ConsentAdmin = $policy.ConsentPromptBehaviorAdmin
    Runs         = @()
}

if ($elevated) { Write-Warning 'This terminal has administrator rights. WinGet then asks for no elevation. The result will say so.' }

function Get-PackagePlaces {
    param([string]$Id)
    # A portable package is a directory. An installer writes an uninstall key.
    $places = @()
    foreach ($root in @($env:ProgramFiles, ${env:ProgramFiles(x86)})) { if ($root -and (Test-Path -Path (Join-Path $root "WinGet\Packages\$Id*"))) { $places += 'machine directory' } }

    foreach ($account in Get-ChildItem -LiteralPath (Split-Path -Parent $env:USERPROFILE) -Directory -ErrorAction SilentlyContinue) {
        if (Test-Path -Path (Join-Path $account.FullName "AppData\Local\Microsoft\WinGet\Packages\$Id*")) { $places += "user directory of $($account.Name)" }
    }

    $word = ($Id -split '\.')[-1] -replace '\+', ''
    $keys = @{ 'machine uninstall key' = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'; 'user uninstall key' = 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*' }

    foreach ($place in $keys.Keys) {
        $found = @(Get-ItemProperty -Path $keys[$place] -ErrorAction SilentlyContinue | Where-Object { $_.PSObject.Properties['DisplayName'] -and ($_.DisplayName -replace '[^A-Za-z0-9]', '') -like "*$word*" })
        if ($found.Count -gt 0) { $places += $place }
    }

    return , $places
}

function Invoke-Run {
    param([string]$Name, [switch]$Mark)

    $lines = @(
        '$schema: https://raw.githubusercontent.com/PowerShell/DSC/main/schemas/2023/08/config/document.json'
        'metadata:'
        '  winget:'
        '    processor:'
        '      identifier: dscv3'
        'resources:'
    )

    foreach ($id in $Machine + $User) {
        $lines += '  - type: Microsoft.WinGet/Package'
        $lines += "    name: $($id -replace '[^A-Za-z0-9]', '-')"

        if ($Mark -and $Machine -contains $id) {
            $lines += '    metadata:'
            $lines += '      winget:'
            $lines += '        securityContext: elevated'
        }

        $lines += '    properties:'
        $lines += "      id: $id"
        $lines += '      source: winget'
    }

    $document = Join-Path $Out "spike-$Name.winget"
    [IO.File]::WriteAllText($document, ($lines -join "`n") + "`n")
    Write-Host ''
    Write-Host "==> Run '$Name'. Count the UAC prompts, and note the program name that each one shows." -ForegroundColor Cyan
    # No capture and no redirection: WinGet draws its progress on the console.
    & winget configure -f $document --accept-configuration-agreements
    $run = [ordered]@{ Name = $Name; Marked = [bool]$Mark; ExitCode = $LASTEXITCODE; Packages = [ordered]@{} }

    foreach ($id in $Machine + $User) {
        & winget list --id $id --exact --source winget | Out-Null
        $run.Packages[$id] = [ordered]@{ Installed = $LASTEXITCODE -eq 0; Places = (Get-PackagePlaces $id) }
    }

    $run.Prompts = Read-Host 'How many UAC prompts did you see in this run'
    $run.PromptNames = Read-Host 'Which program names did the prompts show'
    Write-Host "==> Uninstall the packages of run '$Name'. Each uninstaller can ask for elevation." -ForegroundColor Cyan
    $run.Uninstall = [ordered]@{}

    foreach ($id in $Machine + $User) {
        & winget uninstall --id $id --exact --source winget --silent
        $run.Uninstall[$id] = $LASTEXITCODE
    }

    return $run
}

foreach ($id in $Machine + $User) {
    & winget list --id $id --exact --source winget | Out-Null
    if ($LASTEXITCODE -eq 0) { throw "'$id' is installed already. Name packages that this host does not have, with -Machine and -User." }
}

$result.Runs += Invoke-Run -Name 'without-mark'
$result.Runs += Invoke-Run -Name 'with-mark' -Mark
$path = Join-Path $Out 'result.json'
[IO.File]::WriteAllText($path, (ConvertTo-Json $result -Depth 6))
Write-Host ''
Write-Host "Wrote $path." -ForegroundColor Green
Write-Host 'Pass: the marked run shows one prompt, installs all three, and has the user package in a user place of your own account.'
