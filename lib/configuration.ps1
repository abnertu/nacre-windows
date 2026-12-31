# Configuration: core defaults, then the role chain, then the machine file.
# A later layer overrides scalars and merges maps key by key. Maps keyed by
# an identifier let a layer disable a default with Enable = $false.
Set-StrictMode -Version Latest

$script:VitraSchemaVersion = 1

# Leaf types: 'bool', 'int', 'string'. A map with '*' takes any key.
$script:VitraSchema = @{
    SchemaVersion = 'int'
    Role          = 'string'
    ConfigHome    = 'string'
    Packages      = @{ '*' = @{ Enable = 'bool'; Version = 'string'; Hold = 'bool'; Source = 'string' } }
    Files         = @{ '*' = 'bool' }
    Sources       = @{ '*' = @{ Enable = 'bool'; Repo = 'string'; Target = 'string'; HerdrPlugin = 'bool' } }
    # Source name -> absolute path of a local worktree, linked instead of the pin.
    Development   = @{ '*' = 'string' }
    # Tool name -> a program in a GitHub release archive, pinned in the lock files.
    Tools         = @{ '*' = @{ Enable = 'bool'; Repo = 'string'; Asset = 'string'; Executable = 'string' } }
    # Gallery Id -> a PowerShell Gallery module, pinned in the lock files.
    Modules       = @{ '*' = @{ Enable = 'bool'; AcceptLicense = 'bool' } }
    Checkhealth   = @{ Commands = @{ '*' = 'bool' } }
}

$script:VitraPackageSources = @('winget', 'msstore')
$script:VitraRepoPattern = '^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$'
$script:VitraAssetPattern = '^[A-Za-z0-9][A-Za-z0-9._+-]*$'

function Import-VitraDataFile {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw "Missing file '$Path'." }

    try {
        # Import-PowerShellDataFile evaluates no code; it accepts constants only.
        return (Import-PowerShellDataFile -LiteralPath $Path)
    } catch {
        throw "Cannot read '$Path': $($_.Exception.Message)"
    }
}

function Test-VitraLeaf {
    param($Value, [string]$Type)

    switch ($Type) {
        'bool' { return ($Value -is [bool]) }
        'int' { return ($Value -is [int]) }
        'string' { return ($Value -is [string]) }
    }

    throw "Unknown schema type '$Type'."
}

function Test-VitraShape {
    param($Value, $Schema, [string]$Path, [System.Collections.Generic.List[string]]$Errors)

    if ($Schema -is [string]) {
        if (-not (Test-VitraLeaf $Value $Schema)) {
            $Errors.Add("$Path must be a $Schema.")
        }

        return
    }

    if (-not ($Value -is [System.Collections.IDictionary])) {
        $Errors.Add("$Path must be a map (@{ ... }).")
        return
    }

    foreach ($key in $Value.Keys) {
        $child = "$Path.$key"

        if ($Schema.ContainsKey('*')) {
            if (-not ([string]$key)) { $Errors.Add("$Path has an empty key."); continue }
            Test-VitraShape $Value[$key] $Schema['*'] $child $Errors
        } elseif ($Schema.ContainsKey($key)) {
            Test-VitraShape $Value[$key] $Schema[$key] $child $Errors
        } else {
            $Errors.Add("$child is not a known setting.")
        }
    }
}

# Expand the shorthand '<id>' = $true / $false into @{ Enable = ... }.
function ConvertTo-VitraNormalLayer {
    param([System.Collections.IDictionary]$Layer)
    $result = @{}
    foreach ($key in $Layer.Keys) { $result[$key] = $Layer[$key] }

    foreach ($section in @('Packages', 'Sources', 'Tools', 'Modules')) {
        if ($result.ContainsKey($section) -and $result[$section] -is [System.Collections.IDictionary]) {
            $map = @{}

            foreach ($id in $result[$section].Keys) {
                $entry = $result[$section][$id]
                if ($entry -is [bool]) { $entry = @{ Enable = $entry } }
                $map[$id] = $entry
            }

            $result[$section] = $map
        }
    }

    return $result
}

function Copy-VitraValue {
    param($Value)

    if ($Value -is [System.Collections.IDictionary]) {
        $copy = @{}
        foreach ($key in $Value.Keys) { $copy[$key] = Copy-VitraValue $Value[$key] }
        return $copy
    }

    if ($Value -is [System.Array]) { return , @($Value | ForEach-Object { Copy-VitraValue $_ }) }
    return $Value
}

function Merge-VitraLayer {
    param([System.Collections.IDictionary]$Base, [System.Collections.IDictionary]$Overlay)
    $result = Copy-VitraValue $Base

    foreach ($key in $Overlay.Keys) {
        if ($result.ContainsKey($key) -and
            $result[$key] -is [System.Collections.IDictionary] -and
            $Overlay[$key] -is [System.Collections.IDictionary]) {
            $result[$key] = Merge-VitraLayer $result[$key] $Overlay[$key]
        } else {
            $result[$key] = Copy-VitraValue $Overlay[$key]
        }
    }

    return $result
}

function Read-VitraLayer {
    param([string]$Path, [string[]]$Exclude = @())
    $data = Import-VitraDataFile $Path
    $layer = @{}

    foreach ($key in $data.Keys) {
        if ($Exclude -notcontains $key) { $layer[$key] = $data[$key] }
    }

    $layer = ConvertTo-VitraNormalLayer $layer
    $errors = New-Object 'System.Collections.Generic.List[string]'

    if ($layer.ContainsKey('Doctor')) {
        $errors.Add('Settings.Doctor was renamed to Checkhealth.')
        $layer.Remove('Doctor')
    }

    Test-VitraShape $layer $script:VitraSchema 'Settings' $errors

    if ($errors.Count -gt 0) {
        throw ("Invalid settings in '$Path':`n  " + ($errors -join "`n  "))
    }

    return @{ Data = $data; Layer = $layer }
}

function Get-VitraRoleChain {
    param([string]$CoreRoot, [string]$Role)
    $chain = @()
    $seen = @{}
    $name = $Role

    while ($name) {
        if ($name -notmatch '^[a-z][a-z0-9-]*$') { throw "Invalid role name '$name'." }
        if ($seen.ContainsKey($name)) { throw "Role '$name' extends itself through '$($chain -join ' -> ')'." }
        $seen[$name] = $true
        $path = Join-Path (Join-Path $CoreRoot 'roles') "$name.psd1"

        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
            $known = @(Get-ChildItem -LiteralPath (Join-Path $CoreRoot 'roles') -Filter '*.psd1' | ForEach-Object { $_.BaseName })
            throw "Unknown role '$name'. Known roles: $($known -join ', ')."
        }

        $read = Read-VitraLayer -Path $path -Exclude @('Extends')
        $chain = @(@{ Name = $name; Path = $path; Layer = $read.Layer }) + $chain
        $name = $null

        if ($read.Data.ContainsKey('Extends')) {
            if (-not ($read.Data['Extends'] -is [string])) { throw "Extends in '$path' must be a string." }
            $name = $read.Data['Extends']
        }
    }

    return , $chain
}

# A module name becomes a directory name under each module root. Windows
# strips a trailing dot and cannot make a device name, and the
# machine wrapper reserves the name 'core'.
function Test-VitraModuleName {
    param([string]$Name)
    if ($Name -cnotmatch '^[A-Za-z0-9]([A-Za-z0-9._-]*[A-Za-z0-9])?\z' -or $Name.Contains('..')) { return $false }
    if ($Name.Split('.')[0] -imatch '^(CON|PRN|AUX|NUL|COM[0-9]|LPT[0-9])$') { return $false }
    return ($Name -ine 'core')
}

function Add-VitraToolErrors {
    param([System.Collections.IDictionary]$Tools, [System.Collections.Generic.List[string]]$Errors)
    $executables = @{}

    foreach ($name in (Get-VitraSortedKeys $Tools)) {
        $tool = $Tools[$name]
        if ($name -notmatch '^[A-Za-z][A-Za-z0-9]*$') { $Errors.Add("Tools.$name must be a name of letters and digits.") }
        if (-not $tool.ContainsKey('Enable')) { $Errors.Add("Tools.$name needs Enable.") }
        if (-not $tool['Enable']) { continue }
        if ([string]$tool['Repo'] -notmatch $script:VitraRepoPattern) { $Errors.Add("Tools.$name.Repo must be a GitHub 'owner/name'.") }
        if ([string]$tool['Asset'] -notmatch $script:VitraAssetPattern) { $Errors.Add("Tools.$name.Asset must be the file name of a release asset.") }
        $executable = [string]$tool['Executable']

        if ($executable -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]*\.exe$') {
            $Errors.Add("Tools.$name.Executable must be the name of an .exe file in the asset.")
        } elseif ($executables.ContainsKey($executable)) {
            $Errors.Add("Tools.$name and Tools.$($executables[$executable]) have the same Executable '$executable'.")
        } else {
            $executables[$executable] = $name
        }
    }
}

function Assert-VitraConfiguration {
    param([System.Collections.IDictionary]$Config)
    $errors = New-Object 'System.Collections.Generic.List[string]'
    $configHome = [string]$Config['ConfigHome']

    if (-not $configHome -or [System.IO.Path]::IsPathRooted($configHome) -or
        ($configHome -split '[\\/]') -contains '..') {
        $errors.Add("ConfigHome must be a path inside the home directory, such as '.config'.")
    }

    foreach ($id in $Config['Packages'].Keys) {
        $package = $Config['Packages'][$id]
        if ($id -notmatch '^[A-Za-z0-9][A-Za-z0-9._+-]*$') { $errors.Add("Packages.$id is not a valid package identifier.") }
        if (-not $package.ContainsKey('Enable')) { $errors.Add("Packages.$id needs Enable.") }

        if ($package.ContainsKey('Source') -and $script:VitraPackageSources -notcontains $package['Source']) {
            $errors.Add("Packages.$id.Source must be one of: $($script:VitraPackageSources -join ', ').")
        }
    }

    foreach ($name in $Config['Sources'].Keys) {
        $source = $Config['Sources'][$name]
        if ($name -notmatch '^[A-Za-z][A-Za-z0-9]*$') { $errors.Add("Sources.$name must be a name of letters and digits.") }
        if ([string]::Equals($name, 'core', [StringComparison]::OrdinalIgnoreCase)) { $errors.Add("Sources.$name uses the reserved source name 'core'.") }
        if (-not $source.ContainsKey('Enable')) { $errors.Add("Sources.$name needs Enable.") }
        if (-not $source['Enable']) { continue }

        if (-not $source.ContainsKey('Repo') -or $source['Repo'] -notmatch $script:VitraRepoPattern) {
            $errors.Add("Sources.$name.Repo must be a GitHub 'owner/name'.")
        }

        if (-not $source.ContainsKey('Target') -or $source['Target'] -notmatch '^[A-Za-z0-9_.-]+$' -or $source['Target'] -match '^\.+$') {
            $errors.Add("Sources.$name.Target must be one directory name under ConfigHome.")
        }

        if ($source.ContainsKey('HerdrPlugin') -and $source['HerdrPlugin'] -and
            -not ($Config['Packages'].ContainsKey('Herdr.Herdr') -and $Config['Packages']['Herdr.Herdr']['Enable'])) {
            $errors.Add("Sources.$name is a Herdr plugin, so it needs the package 'Herdr.Herdr'. Enable the package or disable the source.")
        }
    }

    Add-VitraToolErrors -Tools $Config['Tools'] -Errors $errors

    foreach ($name in $Config['Modules'].Keys) {
        if (-not (Test-VitraModuleName ([string]$name))) {
            $errors.Add("Modules.$name is not a valid module name. Device names, such as 'CON', and 'core' are reserved.")
        }

        if (-not $Config['Modules'][$name].ContainsKey('Enable')) { $errors.Add("Modules.$name needs Enable.") }
    }

    foreach ($name in $Config['Development'].Keys) {
        $match = @($Config['Sources'].Keys | Where-Object { [string]$_ -ieq [string]$name })

        if ($match.Count -ne 1 -or -not $Config['Sources'][$match[0]]['Enable']) {
            $errors.Add("Development.$name names no enabled source.")
        }

        $path = [string]$Config['Development'][$name]

        if (-not $path -or -not [System.IO.Path]::IsPathRooted($path) -or $path -notmatch '^[A-Za-z]:\\') {
            $errors.Add("Development.$name must be an absolute path, such as 'C:\Users\you\codebase\nvim'.")
        }
    }

    if ($errors.Count -gt 0) {
        throw ("Invalid configuration:`n  " + ($errors -join "`n  "))
    }
}

function Resolve-VitraConfiguration {
    param([string]$CoreRoot, [string]$MachineRoot)
    $defaults = Read-VitraLayer -Path (Join-Path $CoreRoot 'defaults.psd1')
    $machinePath = Join-Path $MachineRoot 'machine.psd1'
    $machine = Read-VitraLayer -Path $machinePath

    if (-not $machine.Layer.ContainsKey('SchemaVersion')) {
        throw "'$machinePath' must declare SchemaVersion = $($script:VitraSchemaVersion)."
    }

    if ($machine.Layer['SchemaVersion'] -ne $script:VitraSchemaVersion) {
        throw "'$machinePath' declares SchemaVersion $($machine.Layer['SchemaVersion']); this core reads $($script:VitraSchemaVersion)."
    }

    $role = $defaults.Layer['Role']
    if ($machine.Layer.ContainsKey('Role')) { $role = $machine.Layer['Role'] }

    $config = $defaults.Layer

    foreach ($entry in (Get-VitraRoleChain -CoreRoot $CoreRoot -Role $role)) {
        $config = Merge-VitraLayer $config $entry.Layer
    }

    $config = Merge-VitraLayer $config $machine.Layer
    $config['Role'] = $role
    Assert-VitraConfiguration $config
    return $config
}
