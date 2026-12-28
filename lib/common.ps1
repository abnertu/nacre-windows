# Shared helpers. Keep this file ASCII: Windows PowerShell 5.1 reads a
# BOM-less script as the ANSI code page.
Set-StrictMode -Version Latest

function Get-NwStateRoot {
    if ($env:NACRE_WINDOWS_STATE) { return $env:NACRE_WINDOWS_STATE }
    if (-not $env:LOCALAPPDATA) { throw 'LOCALAPPDATA is required.' }
    return (Join-Path $env:LOCALAPPDATA 'nacre-windows')
}

# An alternate home is a disposable destination: switch never writes
# persistent environment variables for it.
function Test-NwAlternateHome { return [bool]$env:NACRE_WINDOWS_HOME }

function Get-NwHomeRoot {
    if ($env:NACRE_WINDOWS_HOME) { return $env:NACRE_WINDOWS_HOME }
    return $HOME
}

function New-NwDirectory {
    param([string]$Path)

    if (-not (Test-Path -LiteralPath $Path)) {
        New-Item -ItemType Directory -Force -Path $Path | Out-Null
    }
}

# Generated text is UTF-8 without BOM and uses LF line endings.
function Write-NwText {
    param([string]$Path, [string]$Content)
    $parent = Split-Path -Parent $Path
    if ($parent) { New-NwDirectory $parent }
    $encoding = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($Path, $Content.Replace("`r`n", "`n"), $encoding)
}

function Get-NwTextSha256 {
    param([string]$Text)
    $sha = [System.Security.Cryptography.SHA256]::Create()

    try {
        $bytes = (New-Object System.Text.UTF8Encoding($false)).GetBytes($Text)
        return (($sha.ComputeHash($bytes) | ForEach-Object { $_.ToString('x2') }) -join '')
    } finally {
        $sha.Dispose()
    }
}

function Get-NwFileSha256 {
    param([string]$Path)
    return (Get-FileHash -Algorithm SHA256 -LiteralPath $Path).Hash.ToLowerInvariant()
}

function Get-NwSortedKeys {
    param([System.Collections.IDictionary]$Map)
    [string[]]$keys = @($Map.Keys | ForEach-Object { [string]$_ })
    [System.Array]::Sort($keys, [System.StringComparer]::Ordinal)
    return $keys
}

function ConvertTo-NwJsonString {
    param([string]$Text)
    $builder = New-Object System.Text.StringBuilder
    [void]$builder.Append('"')

    foreach ($char in $Text.ToCharArray()) {
        $code = [int]$char

        switch ($char) {
            '"' { [void]$builder.Append('\"'); continue }
            '\' { [void]$builder.Append('\\'); continue }
            default {
                if ($code -lt 0x20) {
                    [void]$builder.Append(('\u{0:x4}' -f $code))
                } else {
                    [void]$builder.Append($char)
                }
            }
        }
    }

    [void]$builder.Append('"')
    return $builder.ToString()
}

# Deterministic JSON with ordinal key order. ConvertTo-Json formats
# differently in Windows PowerShell 5.1 and PowerShell 7, so content
# hashes would depend on the host.
function ConvertTo-NwJson {
    param($Value, [int]$Depth = 0)
    $pad = '  ' * $Depth
    $inner = '  ' * ($Depth + 1)
    if ($null -eq $Value) { return 'null' }

    if ($Value -is [bool]) {
        if ($Value) { return 'true' }
        return 'false'
    }

    if ($Value -is [string]) { return (ConvertTo-NwJsonString $Value) }

    if ($Value -is [int] -or $Value -is [long]) {
        return $Value.ToString([System.Globalization.CultureInfo]::InvariantCulture)
    }

    if ($Value -is [decimal] -or $Value -is [System.Numerics.BigInteger]) {
        return $Value.ToString([System.Globalization.CultureInfo]::InvariantCulture)
    }

    if ($Value -is [double] -and -not [double]::IsInfinity($Value) -and -not [double]::IsNaN($Value)) {
        return $Value.ToString('R', [System.Globalization.CultureInfo]::InvariantCulture)
    }

    if ($Value -is [System.Collections.IDictionary]) {
        $keys = @(Get-NwSortedKeys $Value)
        if ($keys.Count -eq 0) { return '{}' }

        $items = foreach ($key in $keys) {
            $inner + (ConvertTo-NwJsonString $key) + ': ' + (ConvertTo-NwJson $Value[$key] ($Depth + 1))
        }

        return "{`n" + ($items -join ",`n") + "`n$pad}"
    }

    if ($Value -is [System.Collections.IEnumerable]) {
        $list = @($Value)
        if ($list.Count -eq 0) { return '[]' }
        $items = foreach ($item in $list) { $inner + (ConvertTo-NwJson $item ($Depth + 1)) }
        return "[`n" + ($items -join ",`n") + "`n$pad]"
    }

    throw "Cannot serialize a value of type $($Value.GetType().FullName)."
}

# ConvertFrom-Json in Windows PowerShell 5.1 has no -AsHashtable.
function ConvertTo-NwHashtable {
    param($Value)
    if ($null -eq $Value) { return $null }

    if ($Value -is [System.Management.Automation.PSCustomObject]) {
        $map = @{}

        foreach ($property in $Value.PSObject.Properties) {
            $map[$property.Name] = ConvertTo-NwHashtable $property.Value
        }

        return $map
    }

    if ($Value -is [System.Collections.IEnumerable] -and -not ($Value -is [string])) {
        return , @($Value | ForEach-Object { ConvertTo-NwHashtable $_ })
    }

    return $Value
}

function ConvertFrom-NwJsonToken {
    param($Token)

    switch ($Token.get_Type().ToString()) {
        'Object' {
            $result = @{}

            foreach ($property in $Token.Properties()) {
                $result[$property.Name] = ConvertFrom-NwJsonToken $property.get_Value()
            }

            return $result
        }
        'Array' { return , @($Token.Children() | ForEach-Object { ConvertFrom-NwJsonToken $_ }) }
        default { return $Token.get_Value() }
    }
}

function Read-NwTextForReplace {
    param([string]$Path)
    $stream = [IO.File]::Open($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, ([IO.FileShare]::Read -bor [IO.FileShare]::Delete))
    $reader = [IO.StreamReader]::new($stream)
    try { return $reader.ReadToEnd() } finally { $reader.Dispose() }
}

function Read-NwJson {
    param([string]$Path)
    $text = Read-NwTextForReplace $Path

    if (-not $text.TrimStart().StartsWith('{', [StringComparison]::Ordinal)) {
        throw "'$Path' is not a JSON object."
    }

    if ($PSVersionTable.PSEdition -eq 'Core') {
        $reader = [Newtonsoft.Json.JsonTextReader]::new([IO.StringReader]::new($text))

        try {
            $reader.DateParseHandling = [Newtonsoft.Json.DateParseHandling]::None
            $document = [Newtonsoft.Json.Linq.JObject]::Load($reader)
            if ($reader.Read()) { throw "'$Path' has data after its JSON object." }
            return (ConvertFrom-NwJsonToken $document)
        } finally {
            $reader.Dispose()
        }
    }

    return (ConvertTo-NwHashtable (ConvertFrom-Json $text))
}

function Write-NwJson {
    param([string]$Path, $Value)
    Write-NwText $Path ((ConvertTo-NwJson $Value) + "`n")
}

# Write a record of the state directory in one step, so that a crash leaves the
# earlier record or none. The text is on the disk before the rename. The caller
# holds the state lock, so one name for the temporary file is enough.
function Write-NwRecord {
    param([string]$Path, $Value)
    New-NwDirectory (Split-Path -Parent $Path)
    $temporary = "$Path.tmp"
    $bytes = (New-Object System.Text.UTF8Encoding($false)).GetBytes((ConvertTo-NwJson $Value) + "`n")

    try {
        $stream = [IO.File]::Create($temporary)

        try {
            $stream.Write($bytes, 0, $bytes.Length)
            $stream.Flush($true)
        } finally {
            $stream.Dispose()
        }

        if ([IO.File]::Exists($Path)) {
            [IO.File]::Replace($temporary, $Path, [NullString]::Value)
        } else {
            [IO.File]::Move($temporary, $Path)
        }
    } finally {
        [IO.File]::Delete($temporary)
    }
}

# Run a script block while this process holds a lock of this host. $MutexPath is
# the file or directory that the lock protects, and $MutexKind separates the
# locks of one path. The block sees the variables of its caller, so the names
# here must not hide them.
function Invoke-NwLocked {
    param([string]$MutexKind, [string]$MutexPath, [scriptblock]$MutexBody)
    $mutexKey = Get-NwTextSha256 ([IO.Path]::GetFullPath($MutexPath).TrimEnd('\').ToUpperInvariant())
    $mutex = New-Object Threading.Mutex($false, "Global\nacre-windows-$MutexKind-$mutexKey")
    $mutexHeld = $false

    try {
        # An abandoned lock belongs to this process: its owner ended without a release.
        try { $mutexHeld = $mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $mutexHeld = $true }
        if (-not $mutexHeld) { Write-Host "Another nacre-windows run uses '$MutexPath'. This run waits for its end." }

        # Short waits, because PowerShell handles Ctrl+C only between them.
        while (-not $mutexHeld) {
            try { $mutexHeld = $mutex.WaitOne(500) } catch [Threading.AbandonedMutexException] { $mutexHeld = $true }
        }

        & $MutexBody
    } finally {
        if ($mutexHeld) { $mutex.ReleaseMutex() }
        $mutex.Dispose()
    }
}

# Run a native command attached to the console, so interactive prompts and
# colors work. Callers read $script:NwExitCode after -AllowFailure.
function Invoke-NwNative {
    param([string]$Command, [string[]]$Arguments, [switch]$AllowFailure)
    & $Command @Arguments
    $script:NwExitCode = $LASTEXITCODE

    if (-not $AllowFailure -and $script:NwExitCode -ne 0) {
        throw "'$Command $($Arguments -join ' ')' failed with exit code $($script:NwExitCode)."
    }
}

function Test-NwCommand {
    param([string]$Name)
    return [bool](Get-Command -Name $Name -CommandType Application -ErrorAction SilentlyContinue)
}

# Add persistent PATH entries that this process does not have yet, such as
# the directory of a package that WinGet just installed. Existing process
# entries keep their order.
function Update-NwProcessPath {
    $current = @($env:Path -split ';' | Where-Object { $_ })
    $known = @{}
    foreach ($entry in $current) { $known[$entry.TrimEnd('\').ToLowerInvariant()] = $true }
    $added = @()

    foreach ($scope in @('Machine', 'User')) {
        $raw = [Environment]::GetEnvironmentVariable('Path', $scope)
        if (-not $raw) { continue }

        foreach ($entry in $raw -split ';') {
            $expanded = [Environment]::ExpandEnvironmentVariables($entry.Trim())
            if (-not $expanded) { continue }
            $key = $expanded.TrimEnd('\').ToLowerInvariant()

            if (-not $known.ContainsKey($key)) {
                $known[$key] = $true
                $added += $expanded
            }
        }
    }

    $env:Path = (@($current) + $added) -join ';'
}

# The description in the help block of a script. Get-Help translates its
# headings and wraps the text at the width of the console.
function Get-NwHelpText {
    param([string]$Path)
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($Path, [ref]$null, [ref]$null)
    return $ast.GetHelpContent().Description.TrimEnd()
}
