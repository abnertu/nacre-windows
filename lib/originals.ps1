# Originals: a copy of each home file, tool or source directory that an apply
# without a question would replace, and that is not as Vitra made it. The
# copies stay in the state directory until the operator deletes them.
Set-StrictMode -Version Latest

# The targets of the tools and the source directories that Vitra took over,
# in lowercase. A target is there before Vitra when it exists and this record
# does not name it. The record gets a target one time and keeps it.
function Read-VitraTaken {
    $path = Join-Path (Get-VitraStateRoot) 'taken.json'

    if (Test-Path -LiteralPath $path) {
        try {
            return @((Read-VitraJson $path)['Targets'] | Where-Object { $_ })
        } catch {
            throw "The record '$path' cannot be read: $($_.Exception.Message) It names each tool and each source directory that Vitra took over. Delete the record, then run the command again. The next switch -Yes then copies each of them one more time."
        }
    }

    # A host of a core without this record: the last switch that ended made
    # each of its tools and source directories.
    $generations = @(Get-VitraGenerations)
    if ($generations.Count -eq 0) { return @() }

    try {
        $applied = Read-VitraArtifact $generations[-1].Id -ReceiptOnly
    } catch {
        Write-Verbose "The artifact of the newest generation cannot be read: $($_.Exception.Message)"
        return @()
    }

    return @(@($applied.Archives.Values) + @($applied.Tools.Values | ForEach-Object { $_['Target'] }) | ForEach-Object { $_.ToLowerInvariant() })
}

# Name each tool and each source directory of the build in the record. The
# caller copied what was there, or an apply that ended wrote each one.
function Add-VitraTaken {
    param($Build)
    $taken = @(Read-VitraTaken)
    $all = @($taken + @(@($Build.Archives.Values) + @($Build.Tools.Values | ForEach-Object { $_['Target'] }) | ForEach-Object { $_.ToLowerInvariant() }) | Select-Object -Unique)
    $path = Join-Path (Get-VitraStateRoot) 'taken.json'
    if ($all.Count -ne $taken.Count -or -not (Test-Path -LiteralPath $path)) { Write-VitraRecord $path @{ Targets = $all } }
}

# What the host has at a declared target and Vitra did not make, as @{ Kind;
# Target; Full; Sha256 }. A home file counts when its content is neither the
# declared one nor one that an earlier artifact declared: it was there before
# Vitra, or the operator edited it. A tool or the directory of a source counts
# when Vitra did not take it over yet. An entry with Error could not be read.
function Get-VitraReplacedFiles {
    param($Build, $Withdrawals)
    $homeRoot = Get-VitraHomeRoot

    foreach ($file in $Build.Receipt['Files']) {
        $entry = @{ Kind = 'file'; Target = $file['Target']; Full = (Join-Path $homeRoot ($file['Target'] -replace '/', '\')) }
        $item = Get-Item -LiteralPath $entry.Full -Force -ErrorAction SilentlyContinue
        if (-not $item -or $item.PSIsContainer) { continue }

        try {
            $entry.Sha256 = Get-VitraFileSha256 $entry.Full
        } catch {
            $entry.Error = $_.Exception.Message
            $entry
            continue
        }

        if ($entry.Sha256 -eq $file['Sha256']) { continue }
        $earlier = $Withdrawals.Files[$file['Target'].ToLowerInvariant()]
        if ($earlier -and $earlier.Hashes -contains $entry.Sha256) { continue }
        $entry
    }

    $taken = @(Read-VitraTaken)
    $targets = @($Build.Archives.Values) + @($Build.Tools.Values | ForEach-Object { $_['Target'] })

    foreach ($target in ($targets | Sort-Object)) {
        if ($taken -contains $target.ToLowerInvariant()) { continue }
        $entry = @{ Kind = 'file'; Target = $target; Full = (Join-Path $homeRoot ($target -replace '/', '\')); Sha256 = 'directory' }
        $item = Get-Item -LiteralPath $entry.Full -Force -ErrorAction SilentlyContinue
        if (-not $item) { continue }

        if ($item.PSIsContainer) {
            # A link at the target of a source stops the switch as a source issue.
            if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
            $entry.Kind = 'directory'
        } else {
            try { $entry.Sha256 = Get-VitraFileSha256 $entry.Full } catch { $entry.Error = $_.Exception.Message }
        }

        $entry
    }
}

# A path that Windows reads past its limit of 260 characters. A copy is
# longer than its target by the path of the state directory.
function ConvertTo-VitraLongPath {
    param([string]$Path)
    if ($Path -match '^[A-Za-z]:\\') { return '\\?\' + $Path }
    return $Path
}

function Get-VitraLongPathSha256 {
    param([string]$Path)
    $stream = [IO.File]::OpenRead((ConvertTo-VitraLongPath $Path))
    $sha = [Security.Cryptography.SHA256]::Create()

    try {
        return ([BitConverter]::ToString($sha.ComputeHash($stream)) -replace '-', '').ToLowerInvariant()
    } finally {
        $sha.Dispose()
        $stream.Dispose()
    }
}

# Copy a file, or a directory with each file below it, and compare each copy
# with its file. The copy of the file itself has the content behind a link.
# A link inside a directory is not followed: its path goes to $Links.
function Copy-VitraOriginal {
    param([string]$Path, [string]$Destination, [Collections.Generic.List[string]]$Links, [switch]$Inside)
    $item = Get-Item -LiteralPath $Path -Force

    if ($Inside -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        $Links.Add($Path)
        return
    }

    if ($item.PSIsContainer) {
        [IO.Directory]::CreateDirectory((ConvertTo-VitraLongPath $Destination)) | Out-Null
        foreach ($child in Get-ChildItem -LiteralPath $Path -Force) { Copy-VitraOriginal -Path $child.FullName -Destination (Join-Path $Destination $child.Name) -Links $Links -Inside }
        return
    }

    [IO.Directory]::CreateDirectory((ConvertTo-VitraLongPath (Split-Path -Parent $Destination))) | Out-Null
    [IO.File]::Copy((ConvertTo-VitraLongPath $Path), (ConvertTo-VitraLongPath $Destination), $false)
    if ((Get-VitraLongPathSha256 $Path) -ne (Get-VitraLongPathSha256 $Destination)) { throw "the copy '$Destination' is not the file" }
}

# Copy each entry to originals\<time>\<target>, and print the directory but no
# content. The copies get that name only when each one is complete: until
# then, the directory ends in .partial, and the next call removes it.
# $Saved maps a target to the hash of its copy, so a second call copies only
# what changed since the first one. A file whose equal copy an earlier run
# left is not copied again.
function Save-VitraOriginals {
    param($Build, [object[]]$Files, [hashtable]$Saved)
    $originals = Join-Path (Get-VitraStateRoot) 'originals'
    $new = @()
    $earlierCopies = @()
    $partials = @()

    if (Test-Path -LiteralPath $originals -PathType Container) {
        # Each result is checked: a directory, directly in originals.
        $inside = @(Get-ChildItem -LiteralPath $originals -Force | Where-Object { $_.PSIsContainer -and (Split-Path -Parent $_.FullName).TrimEnd('\') -ieq $originals.TrimEnd('\') })
        $earlierCopies = @($inside | Where-Object { $_.Name -notlike '*.partial' })
        # A link is no partial copy: the delete below would follow no link, but it is not Vitra's.
        $partials = @($inside | Where-Object { $_.Name -like '*.partial' -and -not ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) })
    }

    foreach ($file in ($Files | Where-Object { $Saved[$_.Target] -ne $_.Sha256 })) {
        $kept = $false

        if ($file.Kind -eq 'file' -and -not $file.ContainsKey('Error')) {
            foreach ($earlier in $earlierCopies) {
                $copy = Join-Path $earlier.FullName ($file.Target -replace '/', '\')
                try { $kept = [IO.File]::Exists((ConvertTo-VitraLongPath $copy)) -and (Get-VitraLongPathSha256 $copy) -eq $file.Sha256 } catch { $kept = $false }
                if ($kept) { break }
            }
        }

        if ($kept) { $Saved[$file.Target] = $file.Sha256 } else { $new += $file }
    }

    if ($new.Count -gt 0) {
        if ((Test-Path -LiteralPath $originals) -and -not (Test-Path -LiteralPath $originals -PathType Container)) {
            throw "'$originals' is no directory, so Vitra cannot keep a copy there. Switch replaced no home file. Move it away."
        }

        foreach ($partial in $partials) { [IO.Directory]::Delete((ConvertTo-VitraLongPath $partial.FullName), $true) }

        $directory = Join-Path $originals ((Get-Date).ToUniversalTime().ToString('yyyyMMddTHHmmssfffZ'))
        $links = New-Object 'Collections.Generic.List[string]'

        foreach ($file in $new) {
            try {
                if ($file.ContainsKey('Error')) { throw $file.Error }
                Copy-VitraOriginal -Path $file.Full -Destination (Join-Path "$directory.partial" ($file.Target -replace '/', '\')) -Links $links
            } catch {
                throw "The copy of ~/$($file.Target) to '$directory' failed: $($_.Exception.Message.TrimEnd('.')). Switch replaced no home file. Close the program that holds the file, or move the file away."
            }
        }

        [IO.Directory]::Move((ConvertTo-VitraLongPath "$directory.partial"), (ConvertTo-VitraLongPath $directory))
        foreach ($file in $new) { $Saved[$file.Target] = $file.Sha256 }
        Write-VitraLine -Text 'Copied' -Style Attention -Rest " what this switch replaces and Vitra did not make to '$directory': $(@($new | ForEach-Object { "~/$($_.Target)" }) -join ', ')"
        foreach ($link in $links) { Write-VitraLine -Text 'Left out' -Style Attention -Rest " of the copy, because it is a link: '$link'" }
    }

    # Each copy is complete, so each tool and each source directory is Vitra's now.
    Add-VitraTaken $Build
}

# Whether a person can answer a question of chezmoi. The machine wrapper
# decides the same way for its own questions.
function Test-VitraCanAsk {
    foreach ($argument in [Environment]::GetCommandLineArgs()) {
        if ($argument -match '^-noni(n(t(e(r(a(c(t(i(v(e)?)?)?)?)?)?)?)?)?)?$') { return $false }
    }

    return ($env:VITRA_INTERACTIVE -eq '1' -or -not [Console]::IsInputRedirected)
}

# The targets of the declared home files that chezmoi asks about before it
# writes them: it wrote them, and they changed or went since. Only --force
# avoids the question.
function Get-VitraAskedFiles {
    param($Build)
    $status = Get-VitraHomeStatus $Build
    if ($status.ExitCode -ne 0) { throw "'chezmoi status' failed with exit code $($status.ExitCode): $($status.Lines -join ' ')" }
    $changed = @($status.Lines | Where-Object { $_ -match '^[MD][ADM] (.+)$' } | ForEach-Object { $Matches[1].Replace('\', '/').Trim('/') })
    return @($Build.Receipt['Files'] | ForEach-Object { $_['Target'] } | Where-Object { $changed -contains $_ })
}
