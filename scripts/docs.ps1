<#
.SYNOPSIS
    Write the references in docs/reference from the code and its comments.
.DESCRIPTION
    settings.md   the settings, defaults and comments of defaults.psd1, with
                  the types of the schema in lib/configuration.ps1
    packages.md   the packages, sources, tools and modules of roles/, with the
                  comment of each package
    cli.md        the output of vitra help

    A setting without a comment above it and a package without a comment
    after it fail. -Check writes nothing and exits with 1 when a reference is
    stale.
.EXAMPLE
    pwsh -NoProfile -File scripts/docs.ps1
#>

#Requires -Version 5.1
[CmdletBinding()]
param([switch]$Check)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot

foreach ($file in Get-ChildItem -LiteralPath (Join-Path $root 'lib') -Filter '*.ps1') { . $file.FullName }

# Parse a data file into its top-level map and its comment tokens.
function Read-DataFile {
    param([string]$Path)
    $tokens = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($Path, [ref]$tokens, [ref]$null)
    $map = $ast.Find({ $args[0] -is [System.Management.Automation.Language.HashtableAst] }, $false)
    return @{ Map = $map; Comments = @($tokens | Where-Object { $_.Kind -eq 'Comment' }); Lines = $ast.Extent.Text.Replace("`r`n", "`n") -split "`n" }
}

# The comment lines directly above a line, without the comment sign.
function Get-CommentAbove {
    param($File, [int]$Line)
    $byLine = @{}
    foreach ($comment in $File.Comments) { $byLine[$comment.Extent.StartLineNumber] = $comment.Text -replace '^#\s?', '' }
    $text = @()

    for ($number = $Line - 1; $byLine.ContainsKey($number); $number--) { $text = @($byLine[$number]) + $text }

    return $text
}

function Format-SchemaType {
    param($Schema)
    if ($Schema -is [string]) { return $Schema }
    if ($Schema.ContainsKey('*')) { return "map of $(Format-SchemaType $Schema['*'])" }
    return '{ ' + ((Get-VitraSortedKeys $Schema | ForEach-Object { "$_`: $(Format-SchemaType $Schema[$_])" }) -join '; ') + ' }'
}

function Get-SettingsReference {
    $file = Read-DataFile (Join-Path $root 'defaults.psd1')

    $lines = @(
        '# Setting reference'
        ''
        'Generated from `defaults.psd1` and its comments by `scripts/docs.ps1`. Do not edit it.'
        'Set these settings in the `machine.psd1` of the machine. An unset setting keeps the default or the value of the role.'
    )

    foreach ($pair in $file.Map.KeyValuePairs) {
        $name = $pair.Item1.Extent.Text
        $comment = @(Get-CommentAbove -File $file -Line $pair.Item1.Extent.StartLineNumber)
        if ($comment.Count -eq 0) { throw "defaults.psd1: '$name' has no comment above it." }
        $value = $pair.Item2.Extent
        $source = @($file.Lines[($value.StartLineNumber - 1)..($value.EndLineNumber - 1)])
        $type = "Type: ``$(Format-SchemaType $script:VitraSchema[$name])``."
        if ($source.Count -eq 1) { $type += " Default: ``$($value.Text)``." }
        $lines += @('', "## ``$name``", '', $type, '') + $comment

        if ($source.Count -gt 1) {
            $lines += @('', 'Default:', '', '```powershell') + @($source | ForEach-Object { $_ -replace '^    ', '' }) + '```'
        }
    }

    return $lines
}

# Note that a role declares or withdraws an entry of the package reference.
function Add-RoleEntry {
    param([hashtable]$Entries, [string]$Key, [string]$Role, [bool]$Enable)
    if (-not $Entries.ContainsKey($Key)) { $Entries[$Key] = @{ In = @(); Out = @(); Text = '' } }
    $list = 'Out'
    if ($Enable) { $list = 'In' }
    $Entries[$Key][$list] += "``$Role``"
}

# The role cell: the roles that declare the entry, then those that withdraw it.
function Format-RoleCell {
    param([hashtable]$Entry)
    $cell = $Entry.In -join ', '
    if ($Entry.Out.Count -gt 0) { $cell += ", not $($Entry.Out -join ', ')" }
    return $cell
}

function Get-PackagesReference {
    $defaults = (Read-VitraLayer -Path (Join-Path $root 'defaults.psd1')).Layer
    $packages = @{}
    $content = @{}

    foreach ($path in Get-ChildItem -LiteralPath (Join-Path $root 'roles') -Filter '*.psd1') {
        $role = $path.BaseName
        $file = Read-DataFile $path.FullName
        $layer = (Read-VitraLayer -Path $path.FullName -Exclude 'Extends').Layer
        $comments = @{}
        foreach ($comment in $file.Comments) { $comments[$comment.Extent.StartLineNumber] = $comment.Text -replace '^#\s*', '' }

        foreach ($pair in $file.Map.KeyValuePairs) {
            if ($pair.Item1.Extent.Text -ne 'Packages') { continue }
            $map = $pair.Item2.Find({ $args[0] -is [System.Management.Automation.Language.HashtableAst] }, $false)

            foreach ($package in $map.KeyValuePairs) {
                $id = $package.Item1.Value
                $enable = $layer['Packages'][$id]['Enable']
                Add-RoleEntry -Entries $packages -Key $id -Role $role -Enable $enable
                if (-not $enable) { continue }
                $comment = $comments[$package.Item1.Extent.StartLineNumber]
                if (-not $comment) { throw "$($path.Name): '$id' has no comment with its name in Forma or the reason for it." }
                $packages[$id].Text = $comment
            }
        }

        foreach ($kind in 'Sources', 'Tools', 'Modules') {
            if (-not $layer.ContainsKey($kind)) { continue }

            foreach ($name in $layer[$kind].Keys) {
                if (-not $defaults[$kind].ContainsKey($name)) { throw "$($path.Name): $kind.$name is not in defaults.psd1. Declare it there with Enable = `$false." }
                $key = "$kind $name"
                Add-RoleEntry -Entries $content -Key $key -Role $role -Enable $layer[$kind][$name]['Enable']
                $content[$key].Name = $name
                $content[$key].Kind = $kind.TrimEnd('s').ToLowerInvariant()
                $content[$key].Text = "``$name`` in the PowerShell Gallery"
                if ($defaults[$kind][$name].ContainsKey('Repo')) { $content[$key].Text = "``$($defaults[$kind][$name]['Repo'])``" }
            }
        }
    }

    return @(
        '# Package reference'
        ''
        'Generated from `roles/` and its comments by `scripts/docs.ps1`. Do not edit it.'
        'The `workstation` role extends `minimal`. A machine can withdraw each entry.'
        'The last column names the package of [Forma](https://github.com/abnertu/forma), or says why only Windows has it.'
        ''
        '| WinGet id | Role | In Forma |'
        '| --- | --- | --- |'
        Get-VitraSortedKeys $packages | Where-Object { $packages[$_].In } | ForEach-Object { "| ``$_`` | $(Format-RoleCell $packages[$_]) | $($packages[$_].Text) |" }
        ''
        '## Sources, tools and modules'
        ''
        '| Name | Kind | Role | Origin |'
        '| --- | --- | --- | --- |'
        Get-VitraSortedKeys $content | Where-Object { $content[$_].In } | ForEach-Object { "| ``$($content[$_].Name)`` | $($content[$_].Kind) | $(Format-RoleCell $content[$_]) | $($content[$_].Text) |" }
    )
}

function Get-CliReference {
    return @(
        '# CLI reference'
        ''
        'Generated from `vitra help` by `scripts/docs.ps1`. Do not edit it.'
        ''
        '```text'
        Get-VitraHelpText (Join-Path $root 'vitra-core.ps1')
        '```'
    )
}

$references = [ordered]@{
    'settings.md' = Get-SettingsReference
    'packages.md' = Get-PackagesReference
    'cli.md'      = Get-CliReference
}

$stale = @()

foreach ($name in $references.Keys) {
    $path = Join-Path (Join-Path $root 'docs\reference') $name
    $text = ($references[$name] -join "`n") + "`n"
    if ((Test-Path -LiteralPath $path) -and (Read-VitraTextForReplace $path).Replace("`r`n", "`n") -ceq $text) { continue }
    $stale += $name
    if (-not $Check) { Write-VitraText $path $text; Write-Host "Wrote docs/reference/$name" }
}

if ($Check -and $stale.Count -gt 0) {
    Write-Host "Stale in docs/reference: $($stale -join ', '). Run scripts/docs.ps1."
    exit 1
}

exit 0
