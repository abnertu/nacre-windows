<#
.SYNOPSIS
    Copy the WinGet logs and export the event logs of the demo job.
.DESCRIPTION
    Copies each file of the WinGet log directory that changed since -Since
    to <Out>\winget-logs. The directory comes from the Logs line of
    'winget --info'.

    Writes the events since -Since of the AppX deployment channel to
    <Out>\events. It also lists the event channels that match AppX,
    AppInstaller, WinGet or DesiredState, and exports each of them that has
    an event since -Since.

    The two parts run independently. A WinGet log directory that cannot be
    found or that holds no new file is an error. So is each event log error
    other than a channel without a matching event. The script reports each
    error after both parts.
.EXAMPLE
    pwsh -NoProfile -File docs/assets/demo/collect-logs.ps1 -Since $start -Out out
#>
# Get-Help reads no help block that follows a #Requires line.
#Requires -Version 7.0
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [datetime]$Since,

    [Parameter(Mandatory = $true)]
    [string]$Out
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$deployment = 'Microsoft-Windows-AppXDeploymentServer/Operational'
$patterns = @('*AppX*', '*AppInstaller*', '*WinGet*', '*DesiredState*')

$failures = @()

# Return the WinGet log directory from the Logs line of winget --info.
function Get-WinGetLogDirectory {
    $info = @(& winget --info)
    if ($LASTEXITCODE -ne 0) { throw "winget --info failed with exit code $LASTEXITCODE." }
    $line = $info | Where-Object { $_ -match '^\s*Logs\s+\S' } | Select-Object -First 1
    if (-not $line) { throw "winget --info has no Logs line: $($info -join ' | ')" }
    $directory = [Environment]::ExpandEnvironmentVariables(($line -replace '^\s*Logs\s+', '').Trim())

    if (-not [IO.Path]::IsPathRooted($directory)) {
        throw "The winget --info line '$line' gives no absolute path: '$directory'."
    }

    # With redirected output, winget --info cuts a long value and ends it with
    # an ellipsis. Complete the last segment from the one directory that matches.
    $cut = '(\.\.\.|' + [char]0x2026 + ')$'

    if ($directory -match $cut) {
        $prefix = $directory -replace $cut, ''
        $parent = Split-Path -Parent $prefix
        $leaf = Split-Path -Leaf $prefix
        $matched = @(Get-ChildItem -LiteralPath $parent -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name.StartsWith($leaf, [StringComparison]::OrdinalIgnoreCase) })
        if ($matched.Count -ne 1) { throw "The winget --info line '$line' matches $($matched.Count) directories in '$parent'." }
        $directory = $matched[0].FullName
    }

    if (-not (Test-Path -LiteralPath $directory -PathType Container)) {
        throw "The winget --info line '$line' names the missing directory '$directory'."
    }

    return $directory
}

# Return the events of a channel since -Since. A channel without a matching
# event is empty; each other error is a failure.
function Get-ChannelEvent {
    param([string]$Channel)
    $errors = $null
    $found = @(Get-WinEvent -FilterHashtable @{ LogName = $Channel; StartTime = $Since } -ErrorAction SilentlyContinue -ErrorVariable errors)
    $real = @($errors | Where-Object { $_.FullyQualifiedErrorId -notlike 'NoMatchingEventsFound*' -and [string]$_ -notlike 'No events were found*' })
    if ($real.Count -gt 0) { throw "Get-WinEvent $Channel`: $($real[0])" }
    return @($found | Sort-Object TimeCreated)
}

try {
    $directory = Get-WinGetLogDirectory
    $logs = Join-Path $Out 'winget-logs'
    New-Item -ItemType Directory -Force -Path $logs | Out-Null
    $files = @(Get-ChildItem -LiteralPath $directory -File -Recurse | Where-Object { $_.LastWriteTime -ge $Since })
    if ($files.Count -eq 0) { throw "'$directory' has no WinGet log since $($Since.ToString('o'))." }
    foreach ($file in $files) { Copy-Item -LiteralPath $file.FullName -Destination $logs -Force }
} catch {
    $failures += "WinGet logs: $($_.Exception.Message)"
}

try {
    $events = Join-Path $Out 'events'
    New-Item -ItemType Directory -Force -Path $events | Out-Null
    $errors = $null
    $channels = @(Get-WinEvent -ListLog $patterns -ErrorAction SilentlyContinue -ErrorVariable errors | ForEach-Object { $_.LogName } | Sort-Object -Unique)
    # A pattern without a matching channel is no failure.
    $real = @($errors | Where-Object { $_.FullyQualifiedErrorId -notlike 'NoMatchingLogsFound*' -and [string]$_ -notlike 'There is not an event log*' })
    if ($real.Count -gt 0) { $failures += "Events: Get-WinEvent -ListLog: $($real[0])" }
    [IO.File]::WriteAllLines((Join-Path $events 'channels.txt'), [string[]]$channels)

    foreach ($channel in @($channels + $deployment | Sort-Object -Unique)) {
        try {
            $found = @(Get-ChannelEvent $channel)
        } catch {
            $failures += "Events: $($_.Exception.Message)"
            continue
        }

        if ($found.Count -eq 0 -and $channel -ne $deployment) { continue }

        $text = @($found | ForEach-Object {
                '{0:o} {1} {2} {3}' -f $_.TimeCreated, $_.Id, $_.LevelDisplayName, $_.ProviderName
                "    $(([string]$_.Message) -replace "`r?`n", "`n    ")"
            })

        [IO.File]::WriteAllLines((Join-Path $events (($channel -replace '[\\/:]', '-') + '.txt')), [string[]]$text)
    }
} catch {
    $failures += "Events: $($_.Exception.Message)"
}

if ($failures.Count -gt 0) { throw ($failures -join ' ') }
