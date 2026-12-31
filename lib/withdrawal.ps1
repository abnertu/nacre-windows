# Withdrawal: a home file or a Development link that Vitra made, and that the
# artifact to apply no longer declares, goes. It goes only while the host has
# it as Vitra made it. Packages, module versions, tools and source directories
# stay.
Set-StrictMode -Version Latest

# withdrawn.json: Pending holds the intent of a run, as the entries that it
# deletes. Deleted holds each home file that Vitra deleted, because chezmoi
# still knows the file and would ask before it writes the file again.
function Read-VitraWithdrawn {
    $path = Join-Path (Get-VitraStateRoot) 'withdrawn.json'
    $record = @{ Pending = @(); Deleted = @() }
    if (-not (Test-Path -LiteralPath $path)) { return $record }
    $read = Read-VitraJson $path
    foreach ($key in @('Pending', 'Deleted')) { if ($read.ContainsKey($key) -and $read[$key]) { $record[$key] = @($read[$key]) } }
    return $record
}

function Write-VitraWithdrawn {
    param([System.Collections.IDictionary]$Record)
    Write-VitraRecord (Join-Path (Get-VitraStateRoot) 'withdrawn.json') @{ Pending = @($Record.Pending); Deleted = @($Record.Deleted) }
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
    if ($Entry.Hashes -notcontains (Get-VitraFileSha256 $Entry.Full)) { return 'it was edited on this host' }
    return 'remove'
}

# The entries that the artifact to apply withdraws, as @{ Kind; Target; Full;
# Delete; Text } with the text of a plan line, and Notes for what cannot be
# checked. The earlier declarations are the newest generation, an interrupted
# switch and the intent of an interrupted withdrawal.
function Get-VitraWithdrawals {
    param($Build)
    $files = @{}
    # Files holds the hashes of each home file that an earlier artifact declared.
    $result = @{ Entries = @(); Notes = @(); Files = $files }
    $links = @{}
    $ids = @()
    $generations = Get-VitraGenerations
    if ($generations.Count -gt 0) { $ids += $generations[-1].Id }
    $pending = Join-Path (Get-VitraStateRoot) 'pending.json'

    try {
        if (Test-Path -LiteralPath $pending) { $ids += (Read-VitraJson $pending)['Id'] }

        foreach ($entry in (Read-VitraWithdrawn).Pending) {
            $key = $entry['Target'].ToLowerInvariant()

            if ($entry['Kind'] -eq 'link') {
                $links[$key] = @{ Name = $entry['Name']; Target = $entry['Target']; Paths = @($entry['Paths']) }
            } else {
                $files[$key] = @{ Target = $entry['Target']; Hashes = @($entry['Hashes']) }
            }
        }
    } catch {
        $result.Notes += "withdrawal: a record of the state cannot be read, so what only it names stays: $($_.Exception.Message)"
    }

    foreach ($id in ($ids | Where-Object { $_ -and $_ -ne $Build.Id } | Select-Object -Unique)) {
        try {
            # The receipt names each file and link with its hash. Each plan and
            # each switch comes here, so the files of the artifact stay unread.
            $earlier = Read-VitraArtifact $id -ReceiptOnly
        } catch {
            $result.Notes += "withdrawal: an earlier artifact cannot be read, so what only it declares stays: $($_.Exception.Message)"
            continue
        }

        foreach ($file in $earlier.Receipt['Files']) {
            $key = $file['Target'].ToLowerInvariant()
            if (-not $files.ContainsKey($key)) { $files[$key] = @{ Target = $file['Target']; Hashes = @() } }
            $files[$key].Hashes += $file['Sha256']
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
        $same = @($Build.Links.Values | Where-Object { $_.Target -ieq $link.Target -and $link.Paths -contains $_.Path })
        if ($same.Count -gt 0) { continue }
        $entry = @{ Kind = 'link'; Name = $link.Name; Target = $link.Target; Paths = @($link.Paths); Full = (Join-Path $homeRoot ($link.Target -replace '/', '\')) }
        $state = Get-VitraWithdrawnState $entry
        if ($state -eq 'absent') { continue }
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
        $entry = @{ Kind = 'file'; Target = $file.Target; Hashes = @($file.Hashes); Full = (Join-Path $homeRoot ($file.Target -replace '/', '\')) }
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
# before the first delete, so the next run goes on after an interruption.
function Invoke-VitraWithdrawal {
    param($Withdrawals)
    foreach ($note in $Withdrawals.Notes) { Write-VitraLine -Text "- $note" -Style Attention }
    foreach ($entry in ($Withdrawals.Entries | Where-Object { -not $_.Delete })) { Write-VitraLine -Text 'Kept' -Style Attention -Rest " $($entry.Text)" }
    $remove = @($Withdrawals.Entries | Where-Object { $_.Delete })
    $record = Read-VitraWithdrawn
    if ($remove.Count -eq 0 -and $record.Pending.Count -eq 0) { return }
    $homeRoot = Get-VitraHomeRoot

    # An interrupted run can have deleted a file before it recorded the delete.
    foreach ($entry in ($record.Pending | Where-Object { $_['Kind'] -eq 'file' })) {
        $gone = -not (Test-Path -LiteralPath (Join-Path $homeRoot ($entry['Target'] -replace '/', '\')))
        if ($gone -and $record.Deleted -notcontains $entry['Target']) { $record.Deleted += $entry['Target'] }
    }

    $record.Pending = @($remove | ForEach-Object {
            if ($_.Kind -eq 'link') { @{ Kind = 'link'; Name = $_.Name; Target = $_.Target; Paths = @($_.Paths) } } else { @{ Kind = 'file'; Target = $_.Target; Hashes = @($_.Hashes) } }
        })

    Write-VitraWithdrawn $record

    foreach ($entry in $remove) {
        $state = Get-VitraWithdrawnState $entry
        if ($state -eq 'absent') { continue }

        if ($state -ne 'remove') {
            Write-VitraLine -Text 'Kept' -Style Attention -Rest " '$($entry.Full)': $state."
            continue
        }

        if ($entry.Kind -eq 'link') {
            # Without recursion, this deletes the link and never what it links to.
            [IO.Directory]::Delete((Get-VitraLinkItem $entry.Full).FullName, $false)
            if (Get-VitraLinkItem $entry.Full) { throw "The link '$($entry.Full)' is still there. Remove it, then switch again." }
            Write-VitraLine -Text 'Removed' -Style Good -Rest " the link '$($entry.Full)'. Its target stays."
        } else {
            # The record first: a crash after the delete then loses no entry.
            if ($record.Deleted -notcontains $entry.Target) {
                $record.Deleted += $entry.Target
                Write-VitraWithdrawn $record
            }

            Remove-Item -LiteralPath $entry.Full -Force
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
    $deleted = @((Read-VitraWithdrawn).Deleted)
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
