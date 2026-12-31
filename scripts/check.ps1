<#
.SYNOPSIS
    Run each check of the repository.
.DESCRIPTION
    Tests7   the test suite under PowerShell 7
    Tests5   the test suite under Windows PowerShell 5.1
    Source   the format, the defects and links, the generated references,
             and the whitespace errors of the working tree

    Without -Part, it runs the three parts. It runs each step, also after a
    failed one, and exits with 1 after a failure. A program that is not on
    PATH fails its step. The scripts of Source stop at a missing module or
    tool. CI runs this file, one part in each job.
.EXAMPLE
    pwsh -NoProfile -File scripts/check.ps1
.EXAMPLE
    pwsh -NoProfile -File scripts/check.ps1 -Part Source
#>

# Get-Help reads no help block that follows a #Requires line.
#Requires -Version 5.1
[CmdletBinding()]
param(
    [ValidateSet('All', 'Tests7', 'Tests5', 'Source')]
    [string]$Part = 'All'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$tests = Join-Path (Join-Path $root 'tests') 'run-tests.ps1'

$steps = @(
    @{ Part = 'Tests7'; Name = 'tests under PowerShell 7'; Program = 'pwsh'; Arguments = @('-NoProfile', '-File', $tests) }
    @{ Part = 'Tests5'; Name = 'tests under Windows PowerShell 5.1'; Program = 'powershell.exe'; Arguments = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $tests) }
    @{ Part = 'Source'; Name = 'format'; Program = 'pwsh'; Arguments = @('-NoProfile', '-File', (Join-Path $PSScriptRoot 'format.ps1'), '-Check') }
    @{ Part = 'Source'; Name = 'defects and links'; Program = 'pwsh'; Arguments = @('-NoProfile', '-File', (Join-Path $PSScriptRoot 'lint.ps1')) }
    @{ Part = 'Source'; Name = 'generated references'; Program = 'pwsh'; Arguments = @('-NoProfile', '-File', (Join-Path $PSScriptRoot 'docs.ps1'), '-Check') }
    @{ Part = 'Source'; Name = 'whitespace'; Program = 'git'; Arguments = @('-C', $root, 'diff', '--check') }
)

$failed = @()

foreach ($step in $steps) {
    if ($Part -ne 'All' -and $step.Part -ne $Part) { continue }
    Write-Host "== $($step.Name)"

    if (-not (Get-Command -Name $step.Program -CommandType Application -ErrorAction SilentlyContinue)) {
        Write-Host "'$($step.Program)' is not on PATH."
        $failed += $step.Name
        continue
    }

    $arguments = $step.Arguments
    & $step.Program @arguments
    if ($LASTEXITCODE -ne 0) { $failed += $step.Name }
}

if ($failed.Count -gt 0) {
    Write-Host "Failed: $($failed -join '; ')."
    exit 1
}

Write-Host 'Each check passed.'
exit 0
