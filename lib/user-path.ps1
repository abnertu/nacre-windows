# The User PATH entry for ~/.local/bin, which holds the pinned tools and the
# core commands. No package installer owns that directory.
Set-StrictMode -Version Latest

$script:NwUserBin = '.local/bin'

# [Environment] expands each %VAR% in a value that it reads and loses the
# expandable type in a value that it writes, so use the registry.
function Get-NwUserPath {
    $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Environment')
    if (-not $key) { return '' }

    try {
        return [string]$key.GetValue('Path', '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
    } finally {
        $key.Dispose()
    }
}

function Set-NwUserPath {
    param([string]$Value)
    $key = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey('Environment')

    try {
        $key.SetValue('Path', $Value, [Microsoft.Win32.RegistryValueKind]::ExpandString)
    } finally {
        $key.Dispose()
    }

    # Explorer reads the registry again after this broadcast, which .NET sends
    # with each change of a variable, also of one that does not exist. For a
    # string parameter PowerShell turns $null into "", which .NET 9 and later
    # store as an empty variable.
    [Environment]::SetEnvironmentVariable('NACRE_WINDOWS_BROADCAST', [NullString]::Value, 'User')
}

function Test-NwPathEntry {
    param([string]$Value, [string]$Directory)

    foreach ($entry in $Value -split ';') {
        $expanded = [Environment]::ExpandEnvironmentVariables($entry.Trim().Trim('"')).Replace('/', '\').TrimEnd('\')
        if ($expanded -ieq $Directory) { return $true }
    }

    return $false
}

# The directory that switch adds to the User PATH, or $null.
function Get-NwUserPathAddition {
    param($Build)
    # The persistent variable belongs to the real home, not to an alternate one.
    if (Test-NwAlternateHome) { return $null }
    $targets = @($Build.Receipt['Files'] | ForEach-Object { $_['Target'] }) + @($Build.Tools.Values | ForEach-Object { $_['Target'] })
    if (@($targets | Where-Object { Test-NwPathWithin $_ $script:NwUserBin }).Count -eq 0) { return $null }
    $directory = Join-Path (Get-NwHomeRoot) ($script:NwUserBin -replace '/', '\')
    if (Test-NwPathEntry -Value (Get-NwUserPath) -Directory $directory) { return $null }
    return $directory
}

function Add-NwUserPath {
    param($Build)
    $directory = Get-NwUserPathAddition $Build
    if (-not $directory) { return }
    $entries = @((Get-NwUserPath).TrimEnd(';'), $directory) | Where-Object { $_ }
    Set-NwUserPath ($entries -join ';')
    Write-Host "Added '$directory' to the User PATH."
}
