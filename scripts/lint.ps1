<#
.SYNOPSIS
    Find defects in the scripts, the documents and the workflows.
.DESCRIPTION
    Runs the PSScriptAnalyzer rules below on each PowerShell file. The rules
    find defects and syntax that Windows PowerShell 5.1 cannot read. The
    layout belongs to scripts/format.ps1.

    rumdl checks the Markdown files, with each relative link and each anchor.
    It fetches no external address. actionlint checks the GitHub workflows.
    yamllint checks each tracked YAML file with .yamllint.yml, and taplo
    checks each tracked TOML file. yamllint is a Python package: the script
    stops when the version that scripts/tools.psd1 names is not installed.

    Prints each finding, and exits with 1 after a finding.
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

$findings | ForEach-Object { Write-Host $_ }
$failed = $findings.Count -gt 0

$yaml = @($files | Where-Object { $_ -match '\.ya?ml$' })
$toml = @($files | Where-Object { $_ -match '\.toml$' })
if ($yaml.Count -eq 0 -or $toml.Count -eq 0) { throw 'No YAML file or no TOML file: a tool would check nothing.' }

# yamllint has no program for Windows. Run the pinned version of the Python package.
$wanted = (Import-PowerShellDataFile -LiteralPath (Join-Path $PSScriptRoot 'tools.psd1'))['yamllint']['Version']
if (-not (Get-Command -Name 'python' -CommandType Application -ErrorAction SilentlyContinue)) { throw "Python is not on PATH. yamllint $wanted needs it." }
$installed = "$(& python -m yamllint --version 2>&1)"
if ($installed -notmatch "\b$([regex]::Escape($wanted))$") { throw "yamllint $wanted is not installed. Run: python -m pip install yamllint==$wanted" }
Push-Location -LiteralPath $root
try { & python -m yamllint --strict @yaml } finally { Pop-Location }
if ($LASTEXITCODE -ne 0) { $failed = $true }

foreach ($check in @(@('rumdl', 'check', '--no-cache', '.'), @('actionlint'), (@('taplo', 'lint') + $toml))) {
    $tool = & (Join-Path $PSScriptRoot 'get-tool.ps1') $check[0]
    $arguments = @($check | Select-Object -Skip 1)
    Push-Location -LiteralPath $root
    try { & $tool @arguments } finally { Pop-Location }
    if ($LASTEXITCODE -ne 0) { $failed = $true }
}

if ($failed) { exit 1 }
Write-Host 'No finding.'
exit 0
