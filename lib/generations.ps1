# Generations: the artifacts that a switch applied, oldest first. A rollback
# applies the artifact of an earlier generation again.
Set-StrictMode -Version Latest

# Read one record of the state directory, or nothing when a crash left it
# incomplete. Such a record must not stop each later command.
function Read-NwRecord {
    param([string]$Path, [string[]]$Keys)

    try {
        $record = Read-NwJson $Path
        foreach ($key in $Keys) { if (-not $record.ContainsKey($key) -or -not $record[$key]) { throw "It has no $key." } }
        return $record
    } catch {
        Write-Warning "Skipped the unreadable record '$Path'. You can delete it."
    }
}

# The records of a directory with these keys, by file name.
function Read-NwRecords {
    param([string]$Directory, [string[]]$Keys)
    $records = @{}
    if (-not (Test-Path -LiteralPath $Directory)) { return $records }

    foreach ($file in Get-ChildItem -LiteralPath $Directory -Filter '*.json' -File) {
        $record = Read-NwRecord -Path $file.FullName -Keys $Keys
        if ($record) { $records[$file.BaseName] = $record }
    }

    return $records
}

# Each generation is @{ Number; Id; Revision; Switched }. A core without
# generations writes only current.json, so a newer switch there to another
# artifact counts as the newest generation.
function Get-NwGenerations {
    $records = Read-NwRecords -Directory (Join-Path (Get-NwStateRoot) 'generations') -Keys 'Id', 'Switched'

    $generations = @(foreach ($number in ($records.Keys | Where-Object { $_ -match '^[1-9][0-9]{0,8}\z' } | ForEach-Object { [int]$_ } | Sort-Object)) {
            $record = $records["$number"]
            @{ Number = $number; Id = $record['Id']; Revision = $record['Revision']; Switched = $record['Switched'] }
        })

    $path = Join-Path (Get-NwStateRoot) 'current.json'

    $current = $null
    if (Test-Path -LiteralPath $path) { $current = Read-NwRecord -Path $path -Keys 'Id', 'Switched' }

    if ($current) {
        $number = 1
        if ($generations.Count -gt 0) { $number = $generations[-1].Number + 1 }

        if ($generations.Count -eq 0 -or ($current['Id'] -ne $generations[-1].Id -and [string]::CompareOrdinal($current['Switched'], $generations[-1].Switched) -gt 0)) {
            $revision = 'unknown'
            if ($current.ContainsKey('Revision')) { $revision = $current['Revision'] }
            $generations += @{ Number = $number; Id = $current['Id']; Revision = $revision; Switched = $current['Switched'] }
        }
    }

    return , $generations
}

# Record a completed switch, unless the newest generation has the same artifact.
# Call it before current.json changes, which can hold the newest generation.
function Add-NwGeneration {
    param([string]$Id, [string]$Revision, [string]$Switched)
    $directory = Join-Path (Get-NwStateRoot) 'generations'
    $generations = Get-NwGenerations
    $new = @()
    $number = 1

    if ($generations.Count -gt 0) {
        $newest = $generations[-1]
        $number = $newest.Number + 1
        if (-not (Test-Path -LiteralPath (Join-Path $directory "$($newest.Number).json"))) { $new += $newest }
    }

    if ($generations.Count -eq 0 -or $newest.Id -ne $Id) { $new += @{ Number = $number; Id = $Id; Revision = $Revision; Switched = $Switched } }

    foreach ($generation in $new) {
        Write-NwRecord (Join-Path $directory "$($generation.Number).json") @{ Id = $generation.Id; Revision = $generation.Revision; Switched = $generation.Switched }
    }
}

function Invoke-NwGenerations {
    $generations = Get-NwGenerations
    if ($generations.Count -eq 0) { Write-Host 'This host has no completed switch.' }

    foreach ($generation in $generations) {
        $marker = ' '
        if ($generation.Number -eq $generations[-1].Number) { $marker = '*' }
        Write-Host ('{0} {1,4}  {2}  {3}' -f $marker, $generation.Number, (Format-NwTime $generation.Switched), $generation.Revision)
    }
}

# Load an artifact as Invoke-NwBuild returns it, after a check of each file
# against the receipt, and of the receipt against the identifier.
function Read-NwArtifact {
    param([string]$Id)
    $path = Join-Path (Join-Path (Get-NwStateRoot) 'builds') $Id
    $receiptPath = Join-Path $path 'receipt.json'
    if ($Id -notmatch '^[0-9a-f]{32}\z' -or -not (Test-Path -LiteralPath $receiptPath)) { throw "The artifact '$path' does not exist." }
    $receipt = Read-NwJson $receiptPath

    if ($receipt['SchemaVersion'] -ne $script:NwSchemaVersion) {
        throw "The artifact '$path' has the schema version $($receipt['SchemaVersion']), and this core reads only version $($script:NwSchemaVersion)."
    }

    $receipt.Remove('Id')
    if ((Get-NwTextSha256 (ConvertTo-NwJson $receipt)).Substring(0, 32) -ne $Id) { throw "The artifact '$path' changed: receipt.json." }
    $receipt['Id'] = $Id
    $expected = @{}
    foreach ($file in $receipt['Files']) { $expected["home/$($file['Path'])"] = $file['Sha256'] }
    foreach ($name in $receipt['Documents'].Keys) { $expected[$name] = $receipt['Documents'][$name] }

    foreach ($item in Get-ChildItem -LiteralPath $path -Recurse -File -Force) {
        $name = Get-NwRelativePath -Root $path -Path $item.FullName
        if ($name -eq 'receipt.json') { continue }
        if (-not $expected.ContainsKey($name) -or (Get-NwFileSha256 $item.FullName) -ne $expected[$name]) { throw "The artifact '$path' changed: $name." }
        $expected.Remove($name)
    }

    if ($expected.Count -gt 0) { throw "The artifact '$path' changed: $((Get-NwSortedKeys $expected) -join ', ') is missing." }
    $config = $receipt['Configuration']
    $targets = Get-NwSourceTargets $config
    $links = @{}
    # The build gives each link as @{ Target; Path }.
    foreach ($name in $receipt['Links'].Keys) { $links[$name] = @{ Target = $receipt['Links'][$name]['Target']; Path = $receipt['Links'][$name]['Path'] } }
    $archives = @{}
    foreach ($name in $targets.Keys) { if (-not $links.ContainsKey($name)) { $archives[$name] = $targets[$name] } }

    return @{ Id = $Id; Path = $path; Receipt = $receipt; Config = $config; Targets = $targets; Archives = $archives; Links = $links; Tools = $receipt['Tools']; Modules = $receipt['Modules'] }
}

# The home files, tools and source directories of an artifact.
function Get-NwHomeTargets {
    param($Build)
    $Build.Receipt['Files'] | ForEach-Object { $_['Target'] }
    $Build.Tools.Values | ForEach-Object { $_['Target'] }
    $Build.Targets.Values
}

function Invoke-NwRollback {
    param([string[]]$Names = @(), [switch]$Yes)
    if ($Names.Count -gt 1 -or ($Names.Count -eq 1 -and $Names[0] -notmatch '^[1-9][0-9]{0,8}\z')) { throw 'Usage: rollback [<generation>], with a number that nacre generations lists.' }

    Invoke-NwLocked -MutexKind 'state' -MutexPath (Get-NwStateRoot) -MutexBody {
        $generations = Get-NwGenerations

        if ($Names.Count -eq 1) {
            $target = $generations | Where-Object { $_.Number -eq [int]$Names[0] }
            if (-not $target) { throw "There is no generation $($Names[0]). nacre generations lists them." }
        } else {
            if ($generations.Count -lt 2) { throw 'There is no earlier generation.' }
            $target = $generations[-2]
        }

        # The newest generation, also through an earlier one with its artifact,
        # brings a host back after a switch that failed. It adds no generation.
        $newest = $generations[-1]
        if ($target.Id -eq $newest.Id) { $target = $newest }
        $build = Read-NwArtifact $target.Id
        Write-Host "Roll back to generation $($target.Number) of $(Format-NwTime $target.Switched): $($build.Path)"

        try {
            $declared = @(Get-NwHomeTargets $build)
            $replaced = @($newest.Id)
            # A failed switch can have applied its artifact in part.
            $pending = Join-Path (Get-NwStateRoot) 'pending.json'
            if (Test-Path -LiteralPath $pending) { $replaced += (Read-NwJson $pending)['Id'] }
            $names = @($replaced | ForEach-Object { Get-NwHomeTargets (Read-NwArtifact $_) } | Where-Object { $declared -notcontains $_ } | Sort-Object -Unique)
            foreach ($name in $names) { Write-Host "Not in generation $($target.Number), but a rollback deletes nothing: ~/$name" }
        } catch {
            Write-Warning "The files that stay are unknown: $($_.Exception.Message)"
        }

        Invoke-NwConvergence -Build $build -Revision $target.Revision -Yes:$Yes
    }
}
