# Originals: a copy of each home file that an apply without a question would
# replace, and that is not as Vitra made it. The copies stay in the state
# directory until the operator deletes them.
Set-StrictMode -Version Latest

# The declared home files that the host has with another content than the
# declared one and than each one that an earlier artifact declared. Such a file
# was there before Vitra, or the operator edited it.
function Get-VitraReplacedFiles {
    param($Build, $Withdrawals)
    $homeRoot = Get-VitraHomeRoot

    foreach ($file in $Build.Receipt['Files']) {
        $full = Join-Path $homeRoot ($file['Target'] -replace '/', '\')
        $item = Get-Item -LiteralPath $full -Force -ErrorAction SilentlyContinue
        if (-not $item -or $item.PSIsContainer) { continue }
        $hash = Get-VitraFileSha256 $full
        if ($hash -eq $file['Sha256']) { continue }
        $earlier = $Withdrawals.Files[$file['Target'].ToLowerInvariant()]
        if ($earlier -and $earlier.Hashes -contains $hash) { continue }
        @{ Target = $file['Target']; Full = $full; Sha256 = $hash }
    }
}

# Copy each file to originals\<time>\<target>, and print the directory but no
# content. $Saved maps a target to the hash of its copy, so a second call
# copies only what changed since the first one.
function Save-VitraOriginals {
    param([object[]]$Files, [hashtable]$Saved)
    $new = @($Files | Where-Object { $Saved[$_.Target] -ne $_.Sha256 })
    if ($new.Count -eq 0) { return }
    $directory = Join-Path (Join-Path (Get-VitraStateRoot) 'originals') ((Get-Date).ToUniversalTime().ToString('yyyyMMddTHHmmssfffZ'))

    foreach ($file in $new) {
        $copy = Join-Path $directory ($file.Target -replace '/', '\')
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $copy) | Out-Null
        Copy-Item -LiteralPath $file.Full -Destination $copy
        if ((Get-VitraFileSha256 $copy) -ne $file.Sha256) { throw "The copy '$copy' is not the file '$($file.Full)'. Switch replaced no file." }
        $Saved[$file.Target] = $file.Sha256
    }

    Write-VitraLine -Text 'Copied' -Style Attention -Rest " each home file that this switch replaces to '$directory': $(@($new | ForEach-Object { "~/$($_.Target)" }) -join ', ')"
}

# Whether a person can answer a question of chezmoi. The machine wrapper
# decides the same way for its own questions.
function Test-VitraCanAsk {
    foreach ($argument in [Environment]::GetCommandLineArgs()) {
        if ($argument -match '^-noni(n(t(e(r(a(c(t(i(v(e)?)?)?)?)?)?)?)?)?)?$') { return $false }
    }

    return ($env:VITRA_INTERACTIVE -eq '1' -or -not [Console]::IsInputRedirected)
}

# The declared home files that chezmoi asks about before it writes them: it
# wrote them, and they changed or went since. Only --force avoids the question.
function Get-VitraAskedFiles {
    param($Build)
    $status = Get-VitraHomeStatus $Build
    if ($status.ExitCode -ne 0) { throw "'chezmoi status' failed with exit code $($status.ExitCode): $($status.Lines -join ' ')" }
    $homeRoot = Get-VitraHomeRoot
    $changed = @($status.Lines | Where-Object { $_ -match '^[MD][ADM] (.+)$' } | ForEach-Object { $Matches[1].Replace('\', '/').Trim('/') })
    return @($Build.Receipt['Files'] | Where-Object { $changed -contains $_['Target'] } | ForEach-Object { Join-Path $homeRoot ($_['Target'] -replace '/', '\') })
}
