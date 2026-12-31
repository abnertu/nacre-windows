# The record of package changes. WinGet has no log of them, so each package
# stage compares the installed packages before and after it.
Set-StrictMode -Version Latest

# Key -> @{ Id; Version } of two exports: $Present has each package, and
# $Known only those with a version that WinGet can read.
function Join-VitraPackageVersions {
    param([System.Collections.IDictionary]$Present, [System.Collections.IDictionary]$Known)
    $packages = @{}

    foreach ($map in @($Present, $Known)) {
        foreach ($key in $map.Keys) {
            $version = 'unknown'
            if ($map[$key].Version) { $version = $map[$key].Version }
            $packages[$key] = @{ Id = $map[$key].Id; Version = $version }
        }
    }

    return $packages
}

# Compare two sets of packages. $States has the state before the stage of each
# package that it worked on. Export does not match each installed package, so for these packages only
# the state tells whether the package was absent. For each other package an
# unknown version is no change, because the source can stop to offer a version.
function Compare-VitraPackageVersions {
    param([System.Collections.IDictionary]$Before, [System.Collections.IDictionary]$After, [System.Collections.IDictionary]$States)
    $changes = @{}

    foreach ($key in @($Before.Keys) + @($After.Keys)) {
        $package = $After[$key]
        if (-not $package) { $package = $Before[$key] }
        $old = ''
        $new = ''
        if ($Before.ContainsKey($key)) { $old = $Before[$key].Version } elseif ($States.ContainsKey($key) -and $States[$key] -ne 'missing') { $old = 'unknown' }
        if ($After.ContainsKey($key)) { $new = $After[$key].Version } elseif ($States.ContainsKey($key)) { $new = 'unknown' }
        if ($old -eq $new) { continue }
        if (-not $States.ContainsKey($key) -and $old -and $new -and @($old, $new) -contains 'unknown') { continue }
        $changes[$package.Id] = @{ Id = $package.Id; Old = $old; New = $new }
    }

    return , @(Get-VitraSortedKeys $changes | ForEach-Object { $changes[$_] })
}

function Save-VitraPackageChanges {
    param([datetime]$Started, [object[]]$Packages, [System.Collections.IDictionary]$Before)
    $present = Invoke-VitraWinGetQuery { Get-VitraWinGetExport }
    $known = Invoke-VitraWinGetQuery { Get-VitraWinGetExport -IncludeVersions }
    $after = Join-VitraPackageVersions -Present $present -Known $known

    # Export does not match each package that the stage installed.
    foreach ($package in $Packages) {
        if ($package.State -ne 'missing' -or $after.ContainsKey($package.Key)) { continue }

        try {
            if (Invoke-VitraWinGetQuery { Test-VitraWinGetInstalled -Id $package.Id -Source $package.Source }) { $after[$package.Key] = @{ Id = $package.Id; Version = 'unknown' } }
        } catch {
            Write-Warning "vitra changes will not show $($package.Id): $($_.Exception.Message)"
        }
    }

    $states = @{}
    foreach ($package in $Packages) { $states[$package.Key] = $package.State }
    $changes = Compare-VitraPackageVersions -Before $Before -After $after -States $states
    if ($changes.Count -eq 0) { return }
    $path = Join-Path (Join-Path (Get-VitraStateRoot) 'changes') ($Started.ToString('yyyyMMddTHHmmssfff', [Globalization.CultureInfo]::InvariantCulture) + '.json')
    Write-VitraRecord $path @{ Started = $Started.ToString('o'); Packages = $changes }
}

# Print the changes of the newest recorded run, or of each run since a time.
function Invoke-VitraChanges {
    param([string[]]$Names = @())
    $records = Read-VitraRecords -Directory (Join-Path (Get-VitraStateRoot) 'changes') -Keys 'Started', 'Packages'
    $runs = @(Get-VitraSortedKeys $records | ForEach-Object { $records[$_] })
    $culture = [Globalization.CultureInfo]::InvariantCulture

    if ($Names.Count -gt 0) {
        $since = [DateTimeOffset]::MinValue
        # A date and a time without quotes are two arguments.
        $text = $Names -join ' '
        if (-not [DateTimeOffset]::TryParse($text, $culture, [Globalization.DateTimeStyles]::AssumeLocal, [ref]$since)) { throw "'$text' is no time. Give one such as 2026-01-31 or '2026-01-31 18:00'." }
        $runs = @($runs | Where-Object { [DateTimeOffset]::Parse($_['Started'], $culture) -ge $since })
    } elseif ($runs.Count -gt 0) {
        $runs = @($runs[-1])
    }

    if ($runs.Count -eq 0) { Write-VitraLine -Text 'No recorded package change.' }

    foreach ($run in $runs) {
        Write-VitraLine -Text (Format-VitraTime $run['Started']) -Style Heading

        # In this record, - is a package that went, not the note of a plan.
        foreach ($package in $run['Packages']) {
            if (-not $package['Old']) {
                Write-VitraLine -Text "+ $($package['Id']) $($package['New'])" -Style Good
            } elseif (-not $package['New']) {
                Write-VitraLine -Text "- $($package['Id']) $($package['Old'])" -Style Removed
            } else {
                Write-VitraLine -Text "~ $($package['Id']) $($package['Old']) -> $($package['New'])" -Style Waits
            }
        }
    }
}
