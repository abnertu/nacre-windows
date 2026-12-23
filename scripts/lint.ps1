<#
.SYNOPSIS
    Find script defects and broken Markdown links.
.DESCRIPTION
    Runs the PSScriptAnalyzer rules below on each PowerShell file. The rules
    find defects and syntax that Windows PowerShell 5.1 cannot read. The
    layout belongs to scripts/format.ps1.

    Checks each relative link and each anchor in the Markdown files. It
    fetches no external address.

    Prints one line for each finding, and exits with 1 after a finding.
.EXAMPLE
    pwsh -NoProfile -File scripts/lint.ps1
#>

#Requires -Version 7.0
#Requires -Modules @{ ModuleName = 'PSScriptAnalyzer'; RequiredVersion = '1.25.0' }
[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot

$rules = @(
    'PSAvoidAssignmentToAutomaticVariable'
    'PSAvoidDefaultValueSwitchParameter'
    'PSAvoidUsingCmdletAliases'
    'PSMisleadingBacktick'
    'PSPossibleIncorrectComparisonWithNull'
    'PSPossibleIncorrectUsageOfAssignmentOperator'
    'PSPossibleIncorrectUsageOfRedirectionOperator'
    'PSReviewUnusedParameter'
    'PSUseApprovedVerbs'
    'PSUseCompatibleSyntax'
    'PSUseDeclaredVarsMoreThanAssignments'
    'PSUseUsingScopeModifierInNewRunspaces'
)

$settings = @{ IncludeRules = $rules; Rules = @{ PSUseCompatibleSyntax = @{ Enable = $true; TargetVersions = @('5.1', '7.0') } } }
$files = @(& git -C $root ls-files --cached --others --exclude-standard | Where-Object { Test-Path -LiteralPath (Join-Path $root $_) })
if ($LASTEXITCODE -ne 0) { throw "git ls-files failed with exit code $LASTEXITCODE." }
$findings = @()

foreach ($name in $files | Where-Object { $_ -match '\.(ps1|psd1)$' }) {
    $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $root $name), [ref]$null, [ref]$null)

    foreach ($record in Invoke-ScriptAnalyzer -Path (Join-Path $root $name) -Settings $settings) {
        if ($record.RuleName -eq 'PSReviewUnusedParameter') {
            # The rule does not see a parameter that a nested function or a
            # script block reads. A fake in a test keeps the real signature.
            $line = $record.Line

            $scope = @($ast.FindAll({
                        $args[0] -is [System.Management.Automation.Language.FunctionDefinitionAst] -and
                        $args[0].Extent.StartLineNumber -le $line -and $args[0].Extent.EndLineNumber -ge $line
                    }, $true) | Select-Object -Last 1)

            $text = $ast.Extent.Text
            if ($scope.Count -gt 0) { $text = $scope[0].Extent.Text }
            $variable = '\$' + [regex]::Escape($record.RuleSuppressionID) + '\b'
            if ($name.StartsWith('tests/') -or [regex]::Matches($text, $variable, 'IgnoreCase').Count -gt 1) { continue }
        }

        $findings += "$name`:$($record.Line): $($record.RuleName): $($record.Message)"
    }
}

# The lines of a Markdown file outside its code blocks.
function Get-MarkdownLine {
    param([string]$Path)
    $fence = $false

    foreach ($line in [IO.File]::ReadAllLines($Path)) {
        if ($line -match '^\s*```') { $fence = -not $fence; $line = '' } elseif ($fence) { $line = '' }
        $line
    }
}

# The anchors that GitHub gives the headings of a file.
function Get-MarkdownAnchor {
    param([string]$Path)
    $seen = @{}

    foreach ($line in Get-MarkdownLine $Path) {
        if ($line -notmatch '^#{1,6}\s+(.+?)\s*$') { continue }
        $text = $Matches[1] -replace '\[([^\]]*)\]\([^)]*\)', '$1'
        $slug = ($text.ToLowerInvariant() -replace '[^\p{L}\p{N}\s_-]', '') -replace '\s', '-'

        if ($seen.ContainsKey($slug)) {
            $seen[$slug]++
            "$slug-$($seen[$slug])"
        } else {
            $seen[$slug] = 0
            $slug
        }
    }
}

foreach ($name in $files | Where-Object { $_ -match '\.md$' }) {
    $path = Join-Path $root $name
    $number = 0

    foreach ($line in Get-MarkdownLine $path) {
        $number++

        foreach ($match in [regex]::Matches(($line -replace '`[^`]*`', ''), '\]\(([^)\s]+)\)')) {
            $link = $match.Groups[1].Value
            if ($link -match '^[a-z][a-z0-9+.-]*:') { continue }
            $file, $anchor = $link -split '#', 2
            $target = $path
            if ($file) { $target = Join-Path (Split-Path -Parent $path) $file }

            if (-not (Test-Path -LiteralPath $target)) {
                $findings += "$name`:$number`: the link '$link' names no file."
            } elseif ($anchor -and @(Get-MarkdownAnchor $target) -cnotcontains $anchor) {
                $findings += "$name`:$number`: the link '$link' names no heading."
            }
        }
    }
}

$findings | ForEach-Object { Write-Host $_ }
if ($findings.Count -gt 0) { exit 1 }
Write-Host "No finding in $($files.Count) files."
exit 0
