# The User PATH entry for ~/.local/bin, which holds the pinned tools and the
# core commands. No package installer owns that directory.
Set-StrictMode -Version Latest

$script:VitraUserBin = '.local/bin'

# [Environment] expands each %VAR% in a value that it reads and loses the
# expandable type in a value that it writes, so use the registry.
function Get-VitraUserPath {
    $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Environment')
    if (-not $key) { return '' }

    try {
        return [string]$key.GetValue('Path', '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
    } finally {
        $key.Dispose()
    }
}

function Set-VitraUserPath {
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
    [Environment]::SetEnvironmentVariable('VITRA_BROADCAST', [NullString]::Value, 'User')
}

function Test-VitraPathEntry {
    param([string]$Value, [string]$Directory)

    foreach ($entry in $Value -split ';') {
        $expanded = [Environment]::ExpandEnvironmentVariables($entry.Trim().Trim('"')).Replace('/', '\').TrimEnd('\')
        if ($expanded -ieq $Directory) { return $true }
    }

    return $false
}

# The directory that the User PATH needs, or $null while no tool and no home
# file is in it.
function Get-VitraUserBin {
    param($Build)
    # The persistent variable belongs to the real home, not to an alternate one.
    if (Test-VitraAlternateHome) { return $null }
    $targets = @($Build.Receipt['Files'] | ForEach-Object { $_['Target'] }) + @($Build.Tools.Values | ForEach-Object { $_['Target'] })
    if (@($targets | Where-Object { Test-VitraPathWithin $_ $script:VitraUserBin }).Count -eq 0) { return $null }
    return (Join-Path (Get-VitraHomeRoot) ($script:VitraUserBin -replace '/', '\'))
}

# The directory that switch adds to the User PATH, or $null.
function Get-VitraUserPathAddition {
    param($Build)
    $directory = Get-VitraUserBin $Build
    if (-not $directory -or (Test-VitraPathEntry -Value (Get-VitraUserPath) -Directory $directory)) { return $null }
    return $directory
}

function Add-VitraUserPath {
    param($Build)
    $directory = Get-VitraUserPathAddition $Build
    if (-not $directory) { return }
    $entries = @((Get-VitraUserPath).TrimEnd(';'), $directory) | Where-Object { $_ }
    Set-VitraUserPath ($entries -join ';')
    Write-VitraLine -Text 'Added' -Style Good -Rest " '$directory' to the User PATH."
}
