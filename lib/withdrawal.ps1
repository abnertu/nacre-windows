# Withdrawal: a home file or a Development link that Vitra made, and that the
# artifact to apply no longer declares, goes. It goes only while the host has
# it as Vitra made it. Packages, module versions, tools and source directories
# stay.
Set-StrictMode -Version Latest

# withdrawn.json: Pending holds the intent of a run, as the entries that it
# deletes. Deleted holds each home file that Vitra deleted, because chezmoi
# still knows the file and would ask before it writes the file again. Kept
# holds each withdrawn home file that stays because it changed, for checkhealth.
function Read-VitraWithdrawn {
    $path = Join-Path (Get-VitraStateRoot) 'withdrawn.json'
    $record = @{ Pending = @(); Deleted = @(); Kept = @() }
    if (-not (Test-Path -LiteralPath $path)) { return $record }

    try {
        $read = Read-VitraJson $path
        foreach ($key in @('Pending', 'Deleted', 'Kept')) { if ($read.ContainsKey($key) -and $read[$key]) { $record[$key] = @($read[$key]) } }
    } catch {
        throw "The record '$path' cannot be read: $($_.Exception.Message) It names the home files that Vitra deleted or kept. Delete the record, then run the command again. chezmoi can then ask before it writes a file again that Vitra deleted."
    }

    return $record
}

function Write-VitraWithdrawn {
    param([System.Collections.IDictionary]$Record)
    Write-VitraRecord (Join-Path (Get-VitraStateRoot) 'withdrawn.json') @{ Pending = @($Record.Pending); Deleted = @($Record.Deleted); Kept = @($Record.Kept) }
}

# The link itself, also when its target is gone, or $null.
function Get-VitraLinkItem {
    param([string]$Path)
    $item = Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
    if ($item -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) { return $item }
}

# What to do with a withdrawn entry now: 'absent', 'remove', or the reason
# why it stays. Withdrawal asks again directly before each delete.
function Get-VitraWithdrawnState {
    param([System.Collections.IDictionary]$Entry)

    if ($Entry.Kind -eq 'link') {
        $link = Get-VitraLinkItem $Entry.Full
        if (-not $link) { return 'absent' }
        $current = ([string](@($link.Target)[0])).TrimEnd('\', '/')
        if (@($Entry.Paths | Where-Object { $_.TrimEnd('\', '/') -ieq $current }).Count -gt 0) { return 'remove' }
        return "it links to '$current' now"
    }

    # A delete through a link would change the target of the link.
    $cursor = Get-VitraHomeRoot
    $parts = @($Entry.Target -split '/')

    for ($index = 0; $index -lt $parts.Count - 1; $index++) {
        $cursor = Join-Path $cursor $parts[$index]
        if (Get-VitraLinkItem $cursor) { return "'$cursor' is a link" }
    }

    $item = Get-Item -LiteralPath $Entry.Full -Force -ErrorAction SilentlyContinue
    if (-not $item) { return 'absent' }
    if ($item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) { return 'it is no file now' }

    # A rollback writes the file again from an earlier artifact. Without that
    # copy, the delete would have no way back.
    $held = @()

    foreach ($source in $Entry.Sources) {
        try {
            if ((Test-Path -LiteralPath $source.Path) -and (Get-VitraFileSha256 $source.Path) -eq $source.Sha256) { $held += $source.Sha256 }
        } catch {
            Write-Verbose "The copy '$($source.Path)' cannot be read: $($_.Exception.Message)"
        }
    }

    # The hash of the file is the last act: the caller deletes directly after it.
    try {
        $hash = Get-VitraFileSha256 $Entry.Full
    } catch {
        # Another program can hold the file.
        return "it cannot be read ($($_.Exception.Message))"
    }

    if ($Entry.Hashes -notcontains $hash) { return 'it was edited on this host' }
    if ($held -notcontains $hash) { return 'no earlier artifact holds its content any more' }
    return 'remove'
}

# The artifacts that can have written to this host and are not the one to
# apply: the newest generation, an interrupted switch, and each switch that
# failed before that one.
function Get-VitraEarlierIds {
    $ids = @()
    $generations = Get-VitraGenerations
    if ($generations.Count -gt 0) { $ids += $generations[-1].Id }
    $path = Join-Path (Get-VitraStateRoot) 'pending.json'

    if (Test-Path -LiteralPath $path) {
        $pending = Read-VitraJson $path
        $ids += $pending['Id']
        if ($pending.ContainsKey('Earlier')) { $ids += @($pending['Earlier']) }
    }

    return @($ids | Where-Object { $_ } | Select-Object -Unique)
}

# The entries that the artifact to apply withdraws, as @{ Kind; Target; Full;
# Delete; Text } with the text of a plan line, and Notes for what cannot be
# checked. Files tells what the earlier artifacts declared.
function Get-VitraWithdrawals {
    param($Build)
    $files = @{}
    # Files holds the hashes of each home file that an earlier artifact declared.
    $result = @{ Entries = @(); Notes = @(); Files = $files }
    $links = @{}
    $ids = @()
    $applied = ''
    $generations = Get-VitraGenerations
    if ($generations.Count -gt 0) { $applied = $generations[-1].Id }
    # A damaged record stops here, before the first change.
    Read-VitraWithdrawn | Out-Null

    try {
        $ids = @(Get-VitraEarlierIds)
    } catch {
        $result.Notes += "withdrawal: pending.json cannot be read, so what only an interrupted switch declared stays: $($_.Exception.Message)"
        if ($applied) { $ids = @($applied) }
    }

    foreach ($id in ($ids | Where-Object { $_ -ne $Build.Id })) {
        try {
            # The receipt names each file and link with its hash. Each plan and
            # each switch comes here, so only the files to delete are read later.
            $earlier = Read-VitraArtifact $id -ReceiptOnly
        } catch {
            $result.Notes += "withdrawal: an earlier artifact cannot be read, so what only it declares stays: $($_.Exception.Message)"
            continue
        }

        foreach ($file in $earlier.Receipt['Files']) {
            $key = $file['Target'].ToLowerInvariant()
            if (-not $files.ContainsKey($key)) { $files[$key] = @{ Target = $file['Target']; Hashes = @(); Sources = @() } }
            $files[$key].Hashes += $file['Sha256']
            $files[$key].Sources += @{ Path = (Join-Path (Join-Path $earlier.Path 'home') ($file['Path'] -replace '/', '\')); Sha256 = $file['Sha256'] }
        }

        foreach ($name in $earlier.Links.Keys) {
            $key = $earlier.Links[$name].Target.ToLowerInvariant()
            if (-not $links.ContainsKey($key)) { $links[$key] = @{ Name = $name; Target = $earlier.Links[$name].Target; Paths = @() } }
            $links[$key].Paths += $earlier.Links[$name].Path
        }
    }

    if ($files.Count -eq 0 -and $links.Count -eq 0) { return $result }
    $homeRoot = Get-VitraHomeRoot
    $declared = @($Build.Receipt['Files'] | ForEach-Object { $_['Target'] }) + @($Build.Tools.Values | ForEach-Object { $_['Target'] })
    $directories = @($Build.Targets.Values)

    foreach ($key in (Get-VitraSortedKeys $links)) {
        $link = $links[$key]
        $entry = @{ Kind = 'link'; Name = $link.Name; Target = $link.Target; Paths = @($link.Paths); Full = (Join-Path $homeRoot ($link.Target -replace '/', '\')) }
        $item = Get-VitraLinkItem $entry.Full
        if (-not $item) { continue }
        # The link on the host decides, not the last declaration: a switch can
        # fail after it declared a new path and before it made the link.
        $current = ([string](@($item.Target)[0])).TrimEnd('\', '/')
        if (@($Build.Links.Values | Where-Object { $_.Target -ieq $link.Target -and $_.Path.TrimEnd('\', '/') -ieq $current }).Count -gt 0) { continue }
        $state = Get-VitraWithdrawnState $entry
        # A link that the operator made at a declared target is a source
        # issue, and nothing is withdrawn.
        if ($state -ne 'remove' -and @($Build.Links.Values | Where-Object { $_.Target -ieq $link.Target }).Count -gt 0) { continue }
        $entry.Delete = $state -eq 'remove'
        $entry.Text = "link $($link.Name): '$($entry.Full)' (withdrawn, but $state; it stays)"
        if ($entry.Delete) { $entry.Text = "link $($link.Name): '$($entry.Full)' (withdrawn; Vitra removes the link and keeps its target)" }
        $result.Entries += $entry
    }

    foreach ($key in (Get-VitraSortedKeys $files)) {
        $file = $files[$key]
        if (@($declared | Where-Object { $_ -ieq $file.Target }).Count -gt 0) { continue }
        # A source or a tool owns the path now.
        if (@($directories | Where-Object { Test-VitraPathWithin $file.Target $_ }).Count -gt 0) { continue }
        $entry = @{ Kind = 'file'; Target = $file.Target; Hashes = @($file.Hashes); Sources = @($file.Sources); Full = (Join-Path $homeRoot ($file.Target -replace '/', '\')) }
        $state = Get-VitraWithdrawnState $entry
        if ($state -eq 'absent') { continue }
        $entry.Delete = $state -eq 'remove'
        $entry.Text = "home file ~/$($file.Target) (withdrawn, but $state; it stays)"
        if ($entry.Delete) { $entry.Text = "home file ~/$($file.Target) (withdrawn; Vitra deletes it)" }
        $result.Entries += $entry
    }

    return $result
}

# The full paths of the links that a withdrawal removes. A source check then
# reads them as absent.
function Get-VitraWithdrawnLinks {
    param($Withdrawals)
    if (-not $Withdrawals) { return @() }
    return @($Withdrawals.Entries | Where-Object { $_.Kind -eq 'link' -and $_.Delete } | ForEach-Object { $_.Full })
}

# Delete each entry that is still as Vitra made it. The intent is on the disk
# before the first delete: a run that stops between a delete and its record
# leaves the target in Pending, and the next run takes an absent one as deleted.
function Invoke-VitraWithdrawal {
    param($Withdrawals)
    foreach ($note in $Withdrawals.Notes) { Write-VitraLine -Text "- $note" -Style Attention }
    foreach ($entry in ($Withdrawals.Entries | Where-Object { -not $_.Delete })) { Write-VitraLine -Text 'Kept' -Style Attention -Rest " $($entry.Text)" }
    $remove = @($Withdrawals.Entries | Where-Object { $_.Delete })
    $record = Read-VitraWithdrawn
    $homeRoot = Get-VitraHomeRoot
    # The newest generation soon no longer declares a kept file, so no later
    # plan names it. The record does, until the file goes.
    $kept = @($record.Kept) + @($Withdrawals.Entries | Where-Object { -not $_.Delete -and $_.Kind -eq 'file' } | ForEach-Object { $_.Target })
    $kept = @($kept | Select-Object -Unique | Where-Object { Test-Path -LiteralPath (Join-Path $homeRoot ($_ -replace '/', '\')) })

    if ($remove.Count -eq 0 -and $record.Pending.Count -eq 0) {
        if (($kept -join '|') -ne ($record.Kept -join '|')) {
            $record.Kept = $kept
            Write-VitraWithdrawn $record
        }

        return
    }

    $record.Kept = $kept

    foreach ($entry in ($record.Pending | Where-Object { $_['Kind'] -eq 'file' })) {
        $gone = -not (Test-Path -LiteralPath (Join-Path $homeRoot ($entry['Target'] -replace '/', '\')))
        if ($gone -and $record.Deleted -notcontains $entry['Target']) { $record.Deleted += $entry['Target'] }
    }

    $record.Pending = @($remove | ForEach-Object { @{ Kind = $_.Kind; Target = $_.Target } })
    Write-VitraWithdrawn $record

    foreach ($entry in $remove) {
        # The check and the delete follow each other with no other work between.
        $state = Get-VitraWithdrawnState $entry

        try {
            if ($state -eq 'remove' -and $entry.Kind -eq 'link') {
                # Without recursion, this deletes the link and never what it links to.
                [IO.Directory]::Delete((Get-VitraLinkItem $entry.Full).FullName, $false)
            } elseif ($state -eq 'remove') {
                Remove-Item -LiteralPath $entry.Full -Force -ErrorAction Stop
            }
        } catch {
            $state = "it cannot be removed ($($_.Exception.Message))"
        }

        if ($state -eq 'absent') { continue }

        if ($state -ne 'remove') {
            Write-VitraLine -Text 'Kept' -Style Attention -Rest " '$($entry.Full)': $state."
            if ($entry.Kind -eq 'file' -and $record.Kept -notcontains $entry.Target) { $record.Kept += $entry.Target }
            continue
        }

        if ($entry.Kind -eq 'link') {
            Write-VitraLine -Text 'Removed' -Style Good -Rest " the link '$($entry.Full)'. Its target stays."
        } else {
            if ($record.Deleted -notcontains $entry.Target) { $record.Deleted += $entry.Target }
            Write-VitraLine -Text 'Deleted' -Style Good -Rest " ~/$($entry.Target), which no declaration holds."
        }
    }

    $record.Pending = @()
    Write-VitraWithdrawn $record
}

# The home files that Vitra deleted and that the artifact declares again.
# chezmoi asks before it writes a file that changed since it wrote it, and
# fails without a terminal. --force is safe for these targets alone, while
# they are absent.
function Get-VitraRestoreTargets {
    param($Build)
    $record = Read-VitraWithdrawn
    $homeRoot = Get-VitraHomeRoot
    # An interrupted withdrawal can have deleted a file before its record.
    $interrupted = @($record.Pending | Where-Object { $_['Kind'] -eq 'file' } | ForEach-Object { $_['Target'] } | Where-Object { -not (Test-Path -LiteralPath (Join-Path $homeRoot ($_ -replace '/', '\'))) })
    $deleted = @(@($record.Deleted) + $interrupted | Select-Object -Unique)
    if ($deleted.Count -eq 0) { return @() }
    $declared = @($Build.Receipt['Files'] | ForEach-Object { $_['Target'] })
    return @($deleted | Where-Object { $declared -contains $_ })
}

# Write the targets of Get-VitraRestoreTargets again, and forget them only
# after chezmoi wrote them. An interrupted run then tries again.
function Restore-VitraWithdrawn {
    param($Build)
    $again = @(Get-VitraRestoreTargets $Build)
    if ($again.Count -eq 0) { return }
    $homeRoot = Get-VitraHomeRoot
    $absent = @($again | ForEach-Object { Join-Path $homeRoot ($_ -replace '/', '\') } | Where-Object { -not (Test-Path -LiteralPath $_) })
    if ($absent.Count -gt 0) { Invoke-VitraNative -Command 'chezmoi' -Arguments (@('apply', '--force') + $absent + (Get-VitraChezmoiArguments $Build.Path)) }
    $record = Read-VitraWithdrawn
    $record.Deleted = @($record.Deleted | Where-Object { $again -notcontains $_ })
    Write-VitraWithdrawn $record
}
