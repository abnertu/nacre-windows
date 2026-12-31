# Shared helpers. Keep this file ASCII: Windows PowerShell 5.1 reads a
# BOM-less script as the ANSI code page.
Set-StrictMode -Version Latest

function Get-VitraStateRoot {
    if ($env:VITRA_STATE) { return $env:VITRA_STATE }
    if (-not $env:LOCALAPPDATA) { throw 'LOCALAPPDATA is required.' }
    return (Join-Path $env:LOCALAPPDATA 'vitra')
}

# An alternate home is a disposable destination: switch never writes
# persistent environment variables for it.
function Test-VitraAlternateHome { return [bool]$env:VITRA_HOME }

function Get-VitraHomeRoot {
    if ($env:VITRA_HOME) { return $env:VITRA_HOME }
    return $HOME
}

function New-VitraDirectory {
    param([string]$Path)

    if (-not (Test-Path -LiteralPath $Path)) {
        New-Item -ItemType Directory -Force -Path $Path | Out-Null
    }
}

# Generated text is UTF-8 without BOM and uses LF line endings.
function Write-VitraText {
    param([string]$Path, [string]$Content)
    $parent = Split-Path -Parent $Path
    if ($parent) { New-VitraDirectory $parent }
    $encoding = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($Path, $Content.Replace("`r`n", "`n"), $encoding)
}

function Get-VitraTextSha256 {
    param([string]$Text)
    $sha = [System.Security.Cryptography.SHA256]::Create()

    try {
        $bytes = (New-Object System.Text.UTF8Encoding($false)).GetBytes($Text)
        return (($sha.ComputeHash($bytes) | ForEach-Object { $_.ToString('x2') }) -join '')
    } finally {
        $sha.Dispose()
    }
}

function Get-VitraFileSha256 {
    param([string]$Path)
    return (Get-FileHash -Algorithm SHA256 -LiteralPath $Path).Hash.ToLowerInvariant()
}

function Get-VitraSortedKeys {
    param([System.Collections.IDictionary]$Map)
    [string[]]$keys = @($Map.Keys | ForEach-Object { [string]$_ })
    [System.Array]::Sort($keys, [System.StringComparer]::Ordinal)
    return $keys
}

function ConvertTo-VitraJsonString {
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
function ConvertTo-VitraJson {
    param($Value, [int]$Depth = 0)
    $pad = '  ' * $Depth
    $inner = '  ' * ($Depth + 1)
    if ($null -eq $Value) { return 'null' }

    if ($Value -is [bool]) {
        if ($Value) { return 'true' }
        return 'false'
    }

    if ($Value -is [string]) { return (ConvertTo-VitraJsonString $Value) }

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
        $keys = @(Get-VitraSortedKeys $Value)
        if ($keys.Count -eq 0) { return '{}' }

        $items = foreach ($key in $keys) {
            $inner + (ConvertTo-VitraJsonString $key) + ': ' + (ConvertTo-VitraJson $Value[$key] ($Depth + 1))
        }

        return "{`n" + ($items -join ",`n") + "`n$pad}"
    }

    if ($Value -is [System.Collections.IEnumerable]) {
        $list = @($Value)
        if ($list.Count -eq 0) { return '[]' }
        $items = foreach ($item in $list) { $inner + (ConvertTo-VitraJson $item ($Depth + 1)) }
        return "[`n" + ($items -join ",`n") + "`n$pad]"
    }

    throw "Cannot serialize a value of type $($Value.GetType().FullName)."
}

# ConvertFrom-Json in Windows PowerShell 5.1 has no -AsHashtable.
function ConvertTo-VitraHashtable {
    param($Value)
    if ($null -eq $Value) { return $null }

    if ($Value -is [System.Management.Automation.PSCustomObject]) {
        $map = @{}

        foreach ($property in $Value.PSObject.Properties) {
            $map[$property.Name] = ConvertTo-VitraHashtable $property.Value
        }

        return $map
    }

    if ($Value -is [System.Collections.IEnumerable] -and -not ($Value -is [string])) {
        return , @($Value | ForEach-Object { ConvertTo-VitraHashtable $_ })
    }

    return $Value
}

function ConvertFrom-VitraJsonToken {
    param($Token)

    switch ($Token.get_Type().ToString()) {
        'Object' {
            $result = @{}

            foreach ($property in $Token.Properties()) {
                $result[$property.Name] = ConvertFrom-VitraJsonToken $property.get_Value()
            }

            return $result
        }
        'Array' { return , @($Token.Children() | ForEach-Object { ConvertFrom-VitraJsonToken $_ }) }
        default { return $Token.get_Value() }
    }
}

function Read-VitraTextForReplace {
    param([string]$Path)
    $stream = [IO.File]::Open($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, ([IO.FileShare]::Read -bor [IO.FileShare]::Delete))
    $reader = [IO.StreamReader]::new($stream)
    try { return $reader.ReadToEnd() } finally { $reader.Dispose() }
}

function Read-VitraJson {
    param([string]$Path)
    $text = Read-VitraTextForReplace $Path

    if (-not $text.TrimStart().StartsWith('{', [StringComparison]::Ordinal)) {
        throw "'$Path' is not a JSON object."
    }

    if ($PSVersionTable.PSEdition -eq 'Core') {
        $reader = [Newtonsoft.Json.JsonTextReader]::new([IO.StringReader]::new($text))

        try {
            $reader.DateParseHandling = [Newtonsoft.Json.DateParseHandling]::None
            $document = [Newtonsoft.Json.Linq.JObject]::Load($reader)
            if ($reader.Read()) { throw "'$Path' has data after its JSON object." }
            return (ConvertFrom-VitraJsonToken $document)
        } finally {
            $reader.Dispose()
        }
    }

    return (ConvertTo-VitraHashtable (ConvertFrom-Json $text))
}

function Write-VitraJson {
    param([string]$Path, $Value)
    Write-VitraText $Path ((ConvertTo-VitraJson $Value) + "`n")
}

# Write a record of the state directory in one step, so that a crash leaves the
# earlier record or none. The text is on the disk before the rename. The caller
# holds the state lock, so one name for the temporary file is enough.
function Write-VitraRecord {
    param([string]$Path, $Value)
    New-VitraDirectory (Split-Path -Parent $Path)
    $temporary = "$Path.tmp"
    $bytes = (New-Object System.Text.UTF8Encoding($false)).GetBytes((ConvertTo-VitraJson $Value) + "`n")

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
function Invoke-VitraLocked {
    param([string]$MutexKind, [string]$MutexPath, [scriptblock]$MutexBody)
    $mutexKey = Get-VitraTextSha256 ([IO.Path]::GetFullPath($MutexPath).TrimEnd('\').ToUpperInvariant())
    $mutex = New-Object Threading.Mutex($false, "Global\vitra-$MutexKind-$mutexKey")
    $mutexHeld = $false

    try {
        # An abandoned lock belongs to this process: its owner ended without a release.
        try { $mutexHeld = $mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $mutexHeld = $true }
        if (-not $mutexHeld) { Write-VitraLine -Text "Another Vitra run uses '$MutexPath'. This run waits for its end." -Style Waits }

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
# colors work. Callers read $script:VitraExitCode after -AllowFailure.
function Invoke-VitraNative {
    param([string]$Command, [string[]]$Arguments, [switch]$AllowFailure)
    & $Command @Arguments
    $script:VitraExitCode = $LASTEXITCODE

    if (-not $AllowFailure -and $script:VitraExitCode -ne 0) {
        throw "'$Command $($Arguments -join ' ')' failed with exit code $($script:VitraExitCode)."
    }
}

function Test-VitraCommand {
    param([string]$Name)
    return [bool](Get-Command -Name $Name -CommandType Application -ErrorAction SilentlyContinue)
}

# Add persistent PATH entries that this process does not have yet, such as
# the directory of a package that WinGet just installed. Existing process
# entries keep their order.
function Update-VitraProcessPath {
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
function Get-VitraHelpText {
    param([string]$Path)
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($Path, [ref]$null, [ref]$null)
    return $ast.GetHelpContent().Description.TrimEnd()
}
