# status and packages: what this machine runs. They change nothing.
Set-StrictMode -Version Latest

# The commit of a checkout, with -dirty for changes, or 'unknown'.
function Get-VitraRevision {
    param([string]$Directory)
    # The cache names the directory of a pinned core after its commit.
    $name = Split-Path -Leaf $Directory
    if ($name -match '^[0-9a-f]{40}$') { return $name.Substring(0, 12) }
    if (-not (Test-VitraCommand 'git')) { return 'unknown' }
    # Windows PowerShell turns redirected native errors into terminating ones.
    $ErrorActionPreference = 'Continue'
    $revision = [string](& git -C $Directory describe --always --dirty --abbrev=12 --exclude '*' 2>$null)
    if ($LASTEXITCODE -ne 0 -or -not $revision) { return 'unknown' }
    return $revision
}

function Get-VitraCoreVersion {
    param([string]$CoreRoot)
    return ([System.IO.File]::ReadAllText((Join-Path $CoreRoot 'VERSION'))).Trim()
}

function Format-VitraTime {
    param([string]$Value)
    $culture = [Globalization.CultureInfo]::InvariantCulture
    return [DateTimeOffset]::Parse($Value, $culture).LocalDateTime.ToString('yyyy-MM-dd HH:mm', $culture)
}

function Invoke-VitraStatus {
    param([string]$CoreRoot, [string]$MachineRoot)
    $state = Get-VitraStateRoot
    $switched = 'unknown'
    $path = Join-Path $state 'current.json'

    $current = $null
    if (Test-Path -LiteralPath $path) { $current = Read-VitraRecord -Path $path -Keys 'Id', 'Switched' }

    if ($current) {
        $revision = 'unknown'
        if ($current.ContainsKey('Revision')) { $revision = $current['Revision'] }
        $generation = (Get-VitraGenerations)[-1].Number
        $switched = "$(Format-VitraTime $current['Switched']) from $revision, generation $generation"
    }

    $pending = 'none'
    $path = Join-Path $state 'pending.json'

    if (Test-Path -LiteralPath $path) {
        $pending = "a switch that started at $(Format-VitraTime (Read-VitraJson $path)['Started']) did not finish; run vitra switch"
    }

    $lines = [ordered]@{
        'Checkout'    = "$MachineRoot ($(Get-VitraRevision $MachineRoot))"
        'Core'        = "$(Get-VitraCoreVersion $CoreRoot) ($(Get-VitraRevision $CoreRoot))"
        'Last switch' = $switched
        'Pending'     = $pending
    }

    foreach ($label in $lines.Keys) {
        Write-VitraLine -Text ('{0,-13}' -f $label) -Style Heading -Rest $lines[$label]
    }
}

# The owner of each package id: the first layer that declares it, which is a
# role or the machine.
function Get-VitraPackageOwners {
    param([System.Collections.IDictionary]$Config, [string]$CoreRoot, [string]$MachineRoot)
    $layers = (Get-VitraRoleChain -CoreRoot $CoreRoot -Role $Config['Role']) + @{ Name = 'machine'; Layer = (Read-VitraLayer -Path (Join-Path $MachineRoot 'machine.psd1')).Layer }
    $owners = @{}

    foreach ($layer in $layers) {
        if (-not $layer.Layer.ContainsKey('Packages')) { continue }
        foreach ($id in $layer.Layer['Packages'].Keys) { if (-not $owners.ContainsKey($id)) { $owners[$id] = $layer.Name } }
    }

    return $owners
}

# Print each declared package, then each other package that WinGet lists.
function Invoke-VitraPackages {
    param([string]$CoreRoot, [string]$MachineRoot, [switch]$Json)
    $config = Resolve-VitraConfiguration -CoreRoot $CoreRoot -MachineRoot $MachineRoot
    $owners = Get-VitraPackageOwners -Config $config -CoreRoot $CoreRoot -MachineRoot $MachineRoot
    $state = Get-VitraPackageState -Config $config -Updates -Versions
    if ($state.Failure) { throw "Cannot read the packages: $($state.Failure)" }
    $rows = @{}
    $declared = @{}

    foreach ($package in $state.Packages) {
        $installed = $package.Installed
        if (-not $installed -and $package.State -ne 'missing') { $installed = 'unknown' }
        $rows[$package.Id] = @{ Id = $package.Id; Owner = $owners[$package.Id]; State = $package.State; Installed = $installed; Version = $package.Version; Hold = $package.Hold }
        $declared[$package.Key] = $true
    }

    foreach ($id in $config['Packages'].Keys) {
        if ($rows.ContainsKey($id)) { continue }
        $source = 'winget'
        if ($config['Packages'][$id].ContainsKey('Source')) { $source = $config['Packages'][$id]['Source'] }
        $key = "$source|$id".ToLowerInvariant()
        $installed = ''
        if ($state.Present.ContainsKey($key)) { $installed = 'unknown' }
        if ($state.Known.ContainsKey($key)) { $installed = $state.Known[$key].Version }
        $rows[$id] = @{ Id = $id; Owner = $owners[$id]; State = 'withdrawn'; Installed = $installed; Version = ''; Hold = $false }
        $declared[$key] = $true
    }

    $unmanaged = @{}

    foreach ($key in $state.Present.Keys) {
        if ($declared.ContainsKey($key)) { continue }
        $installed = 'unknown'
        if ($state.Known.ContainsKey($key)) { $installed = $state.Known[$key].Version }
        $unmanaged[$state.Present[$key].Id] = @{ Id = $state.Present[$key].Id; Installed = $installed }
    }

    if ($Json) {
        $document = @{
            Packages  = @(Get-VitraSortedKeys $rows | ForEach-Object { $rows[$_] })
            Unmanaged = @(Get-VitraSortedKeys $unmanaged | ForEach-Object { $unmanaged[$_] })
        }

        Write-Output (ConvertTo-VitraJson $document)
        return
    }

    $width = (@($rows.Keys) + @($unmanaged.Keys) + 'PACKAGE' | Measure-Object -Property Length -Maximum).Maximum
    $format = "{0,-$width} {1,-12} {2,-10} {3}"
    Write-VitraLine -Text ($format -f 'PACKAGE', 'OWNER', 'STATE', 'INSTALLED') -Style Heading
    # The states of a plan line: a package that switch changes, and one that it leaves.
    $styles = @{ installed = ''; missing = 'Good'; different = 'Waits'; outdated = 'Waits'; withdrawn = 'Quiet' }

    foreach ($id in (Get-VitraSortedKeys $rows)) {
        $row = $rows[$id]
        Write-VitraLine -Text (($format -f $id, $row.Owner, $row.State, $row.Installed).TrimEnd()) -Style $styles[$row.State]
    }

    foreach ($id in (Get-VitraSortedKeys $unmanaged)) { Write-VitraLine -Text ($format -f $id, '-', 'unmanaged', $unmanaged[$id].Installed) -Style Quiet }
}
