# WSL readiness for a declared package that needs it. The check reads the
# registry, the environment and one WMI class. It runs no wsl.exe: the wsl.exe
# of a Windows without WSL can ask to install WSL, for each argument that was
# tried. It changes nothing and needs no administrator rights.
Set-StrictMode -Version Latest

# The packages whose default way to work is WSL 2.
$script:VitraWslPackages = @('RedHat.Podman')
# Podman needs this WSL or a later one.
$script:VitraWslMinimum = '2.5.1'
$script:VitraWslInstall = 'In a terminal with administrator rights, run: wsl --install --no-distribution. Then restart Windows.'

# The machine provider of Podman, as Podman reads it: the variable, then the
# files, else wsl.
function Get-VitraPodmanProvider {
    param([string]$Variable = $env:CONTAINERS_MACHINE_PROVIDER, [string[]]$Files)
    if ($Variable) { return $Variable.Trim().ToLowerInvariant() }

    if (-not $PSBoundParameters.ContainsKey('Files')) {
        $Files = @()

        foreach ($root in @($env:PROGRAMDATA, $env:APPDATA) | Where-Object { $_ }) {
            $Files += Join-Path $root 'containers\containers.conf'
            $drops = Join-Path $root 'containers\containers.conf.d'
            if (Test-Path -LiteralPath $drops) { $Files += @(Get-ChildItem -LiteralPath $drops -Filter '*.conf' -File | Sort-Object Name | ForEach-Object { $_.FullName }) }
        }
    }

    $provider = 'wsl'

    foreach ($file in $Files) {
        if (-not (Test-Path -LiteralPath $file)) { continue }
        $section = ''

        foreach ($line in [IO.File]::ReadAllLines($file)) {
            if ($line -match '^\s*\[([^\]]+)\]') { $section = $Matches[1].Trim() }
            if ($section -eq 'machine' -and $line -match '^\s*provider\s*=\s*["'']([^"'']+)["'']') { $provider = $Matches[1].Trim().ToLowerInvariant() }
        }
    }

    return $provider
}

# What the host says about WSL: the version of the WSL package, whether its
# wsl.exe is there, and the state of the Virtual Machine Platform as
# 'enabled', 'disabled' or 'unknown'.
function Get-VitraWslState {
    $state = @{ Version = ''; Program = $false; Platform = 'unknown' }
    $package = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Lxss\MSI' -ErrorAction SilentlyContinue

    if ($package) {
        if ($package.PSObject.Properties['Version']) { $state.Version = [string]$package.Version }
        if ($package.PSObject.Properties['InstallLocation'] -and $package.InstallLocation) { $state.Program = Test-Path -LiteralPath (Join-Path $package.InstallLocation 'wsl.exe') }
    }

    try {
        $feature = Get-CimInstance -ClassName Win32_OptionalFeature -Filter "Name='VirtualMachinePlatform'" -OperationTimeoutSec 15 -ErrorAction Stop
        # 1 is enabled. 2 is disabled, and 3 is absent.
        if ($feature) { $state.Platform = @{ $true = 'enabled'; $false = 'disabled' }[[int]$feature.InstallState -eq 1] }
    } catch {
        Write-Verbose "The state of the Virtual Machine Platform is unknown: $($_.Exception.Message)"
    }

    return $state
}

# The finding of checkhealth, or nothing when no enabled package needs WSL.
function Get-VitraWslFinding {
    param([System.Collections.IDictionary]$Config, [string]$Provider, $State)
    $needs = @($script:VitraWslPackages | Where-Object { $Config['Packages'].ContainsKey($_) -and $Config['Packages'][$_]['Enable'] })
    if ($needs.Count -eq 0) { return }
    $for = $needs -join ', '
    if (-not $PSBoundParameters.ContainsKey('Provider')) { $Provider = Get-VitraPodmanProvider }
    # Another provider, such as hyperv, needs no WSL. Its state is not checked.
    if ($Provider -ne 'wsl') { return (New-VitraFinding -Label 'wsl' -Fine "$for uses the provider '$Provider', which needs no WSL") }
    if (-not $State) { $State = Get-VitraWslState }
    $problems = @()
    $notes = @()
    $version = $null
    if ($State.Version -match '^\d+(\.\d+){1,3}') { $version = [version]$Matches[0] }

    if (-not $version -or -not $State.Program) {
        $problems += "$for needs WSL 2, and WSL is not installed. $($script:VitraWslInstall)"
    } else {
        if ($version -lt [version]$script:VitraWslMinimum) { $problems += "$for needs WSL $($script:VitraWslMinimum) or later, and this is $($State.Version). Run: wsl --update" }
        if ($State.Platform -eq 'disabled') { $problems += "$for needs the Virtual Machine Platform of Windows, which is off. $($script:VitraWslInstall)" }
        if ($State.Platform -eq 'unknown') { $notes += "WSL $($State.Version) is installed. Windows did not tell whether the Virtual Machine Platform is on." }
    }

    New-VitraFinding -Label 'wsl' -Problems $problems -Notes $notes -Fine "WSL $($State.Version) and the Virtual Machine Platform are ready for $for"
}
