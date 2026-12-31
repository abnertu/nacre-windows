# Test helpers for run-tests.ps1.
Set-StrictMode -Version Latest

function Test {
    param([string]$Name, [scriptblock]$Body)
    $full = "$($script:CurrentFile): $Name"
    if ($full -notlike $Filter) { return }

    try {
        & $Body
        $script:Passed++
        Write-Host "  ok    $full"
    } catch {
        $script:Failed += $full
        Write-Host "  FAIL  $full"
        Write-Host ("        " + ($_.Exception.Message -replace "`n", "`n        "))
    }
}

function Assert-True {
    param([bool]$Condition, [string]$Message)
    if (-not $Condition) { throw $Message }
}

function Assert-Match {
    param([string]$Text, [string]$Pattern, [string]$Message = '')
    if ($Text -notmatch $Pattern) { throw "Expected /$Pattern/ $Message. Output:`n$Text" }
}

# An error message, which PowerShell wraps at the console width: 5.1 breaks
# native error records, and 7 starts each wrapped line of an error view with
# '|'. Compare without whitespace; keep '.*' out of the pattern.
function Assert-ErrorMatch {
    param([string]$Text, [string]$Pattern)
    $flat = ($Text -replace '(?m)^\s*\|', '') -replace '\s+', ''
    if ($flat -notmatch ($Pattern -replace ' ', '')) { throw "Expected the error /$Pattern/. Output:`n$Text" }
}

function Assert-NoMatch {
    param([string]$Text, [string]$Pattern, [string]$Message = '')
    if ($Text -match $Pattern) { throw "Did not expect /$Pattern/ $Message. Output:`n$Text" }
}

function Assert-Throws {
    param([scriptblock]$Body, [string]$Pattern)
    $message = $null
    try { & $Body | Out-Null } catch { $message = $_.Exception.Message }
    if ($null -eq $message) { throw "Expected an error /$Pattern/." }
    Assert-Match $message $Pattern 'in the error'
}

function New-TestRoot {
    $path = Join-Path $script:TempRoot ([guid]::NewGuid().ToString('N').Substring(0, 12))
    New-Item -ItemType Directory -Path $path | Out-Null

    foreach ($name in @('machine', 'state', 'home', 'bin')) {
        New-Item -ItemType Directory -Path (Join-Path $path $name) | Out-Null
    }

    # 'winget configure' first runs the file VITRA_FAKE_WINGET_RUN, as an
    # installer that changes the host during the package stage.
    # Fake native commands log their arguments. An exit code comes from
    # VITRA_FAKE_<COMMAND>_EXIT. 'winget export' writes VITRA_FAKE_WINGET_EXPORT, or
    # an export without packages. 'winget upgrade' prints VITRA_FAKE_WINGET_UPGRADES.
    # Each file in the directory VITRA_FAKE_WINGET_FAIL makes one query fail.
    # 'winget configure' copies its document to log.txt.configure, and then
    # VITRA_FAKE_WINGET_EXPORT_AFTER replaces the export, and
    # VITRA_FAKE_WINGET_INSTALLED_AFTER replaces VITRA_FAKE_WINGET_INSTALLED, and
    # 'winget list' fails for the package VITRA_FAKE_WINGET_BROKEN_AFTER.
    $winget = @(
        '@echo off'
        'if not "%1"=="--version" goto run'
        'if defined VITRA_FAKE_WINGET_VERSION (echo %VITRA_FAKE_WINGET_VERSION%) else (echo v1.12.0)'
        'exit /b 0'
        ':run'
        'echo winget %*>>"%VITRA_FAKE_LOG%"'
        'if "%1"=="configure" goto configure'
        'if defined VITRA_FAKE_WINGET_FAIL for %%f in ("%VITRA_FAKE_WINGET_FAIL%\*") do (del "%%f" & exit /b -1978335231)'
        'if not "%1"=="list" goto export'
        'if defined VITRA_FAKE_WINGET_INSTALLED_AFTER if exist "%VITRA_FAKE_LOG%.configure" set "VITRA_FAKE_WINGET_INSTALLED=%VITRA_FAKE_WINGET_INSTALLED_AFTER%"'
        'if defined VITRA_FAKE_WINGET_BROKEN_AFTER if exist "%VITRA_FAKE_LOG%.configure" if "%3"=="%VITRA_FAKE_WINGET_BROKEN_AFTER%" exit /b -1978335231'
        'echo ;%VITRA_FAKE_WINGET_INSTALLED%; | findstr /i /c:";%3;" >nul && exit /b 0'
        'exit /b -1978335212'
        ':export'
        'if not "%1"=="export" goto upgrade'
        'set "VITRA_EXPORT=%VITRA_FAKE_WINGET_EXPORT%"'
        'echo %* | findstr /c:"--include-versions" >nul && if defined VITRA_FAKE_WINGET_EXPORT_VERSIONS set "VITRA_EXPORT=%VITRA_FAKE_WINGET_EXPORT_VERSIONS%"'
        'if defined VITRA_EXPORT (copy /y "%VITRA_EXPORT%" "%3" >nul) else (echo {"Sources":[]}>"%3")'
        'exit /b 0'
        ':upgrade'
        'if defined VITRA_FAKE_WINGET_UPGRADES (type "%VITRA_FAKE_WINGET_UPGRADES%") else (echo No installed package found matching input criteria.)'
        'exit /b 0'
        ':configure'
        'if defined VITRA_FAKE_WINGET_RUN call "%VITRA_FAKE_WINGET_RUN%"'
        'copy /y "%~3" "%VITRA_FAKE_LOG%.configure" >nul'
        'if defined VITRA_FAKE_WINGET_EXPORT_AFTER copy /y "%VITRA_FAKE_WINGET_EXPORT_AFTER%" "%VITRA_FAKE_WINGET_EXPORT%" >nul'
        'if defined VITRA_FAKE_WINGET_EXIT exit /b %VITRA_FAKE_WINGET_EXIT%'
        'exit /b 0'
    )

    # 'chezmoi apply' waits while the file 'hold' of the test root exists.
    # 'chezmoi status' prints the file VITRA_FAKE_CHEZMOI_STATUS.
    $chezmoi = @(
        '@echo off'
        'echo chezmoi %*>>"%VITRA_FAKE_LOG%"'
        'if "%1"=="status" if defined VITRA_FAKE_CHEZMOI_STATUS type "%VITRA_FAKE_CHEZMOI_STATUS%"'
        'if not "%1"=="apply" goto done'
        ':wait'
        'if exist "%~dp0..\hold" (ping -n 2 127.0.0.1 >nul & goto wait)'
        ':done'
        'if defined VITRA_FAKE_CHEZMOI_EXIT exit /b %VITRA_FAKE_CHEZMOI_EXIT%'
        'exit /b 0'
    )

    [System.IO.File]::WriteAllText((Join-Path $path 'bin\winget.cmd'), ($winget -join "`r`n") + "`r`n")
    [System.IO.File]::WriteAllText((Join-Path $path 'bin\chezmoi.cmd'), ($chezmoi -join "`r`n") + "`r`n")
    [System.IO.File]::WriteAllText((Join-Path $path 'log.txt'), '')
    return $path
}

function Set-TestFile {
    param([string]$Path, [string]$Content)
    $parent = Split-Path -Parent $Path
    if (-not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
    [System.IO.File]::WriteAllText($Path, $Content.Replace("`r`n", "`n"))
}

function New-TestMachine {
    param([string]$Settings = '', [hashtable]$HomeFiles = @{}, [string]$Lock, [switch]$WithoutRoleModules)
    $root = New-TestRoot
    if ($WithoutRoleModules) { $Settings += "`n    Modules = @{ PSReadLine = `$false }" }
    Set-TestFile (Join-Path $root 'machine\machine.psd1') "@{`n    SchemaVersion = 1`n$Settings`n}`n"

    foreach ($relative in $HomeFiles.Keys) {
        Set-TestFile (Join-Path (Join-Path $root 'machine\files') $relative) $HomeFiles[$relative]
    }

    if ($Lock) { Set-TestFile (Join-Path $root 'machine\vitra.lock.json') $Lock }
    return $root
}

# Run a script in a child process of this host with the test environment.
# Returns @{ ExitCode; Output; Log }.
function Invoke-TestScript {
    param([string]$Root, [string]$Script, [string[]]$Arguments = @(), [hashtable]$Environment = @{}, [string[]]$InputText, [switch]$Interactive)

    $variables = @{
        VITRA_STATE    = (Join-Path $Root 'state')
        VITRA_HOME     = (Join-Path $Root 'home')
        VITRA_FAKE_LOG = (Join-Path $Root 'log.txt')
        Path           = (Join-Path $Root 'bin') + ';' + $env:Path
    }

    foreach ($key in $Environment.Keys) { $variables[$key] = $Environment[$key] }
    $saved = @{}

    foreach ($key in $variables.Keys) {
        $saved[$key] = [Environment]::GetEnvironmentVariable($key, 'Process')
        [Environment]::SetEnvironmentVariable($key, $variables[$key], 'Process')
    }

    $hostArguments = @('-NoProfile', '-ExecutionPolicy', 'Bypass')
    if (-not $Interactive) { $hostArguments += '-NonInteractive' }

    # Windows PowerShell 5.1 turns redirected stderr into terminating errors
    # under Stop; the child's own exit code reports failure instead.
    $preference = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'

    try {
        if ($PSBoundParameters.ContainsKey('InputText')) {
            # Piped lines become the child's stdin; an empty array is end of input.
            $output = $InputText | & $script:Shell @hostArguments -File $Script @Arguments 2>&1 | Out-String
        } else {
            $output = & $script:Shell @hostArguments -File $Script @Arguments 2>&1 | Out-String
        }

        $code = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $preference
        foreach ($key in $saved.Keys) { [Environment]::SetEnvironmentVariable($key, $saved[$key], 'Process') }
    }

    return @{
        ExitCode = $code
        Output   = $output
        Log      = [System.IO.File]::ReadAllText((Join-Path $Root 'log.txt'))
    }
}

function Invoke-Vitra {
    param([string]$Root, [string[]]$Arguments, [hashtable]$Environment = @{})
    $script = Join-Path $script:CoreRoot 'vitra-core.ps1'
    return (Invoke-TestScript -Root $Root -Script $script -Arguments ($Arguments + @('-Machine', (Join-Path $Root 'machine'))) -Environment $Environment)
}

# Start a command in the background, with its output in <Root>\<Name>.txt.
function Start-Vitra {
    param([string]$Root, [string]$Name, [string[]]$Arguments, [hashtable]$Environment = @{})
    $start = New-Object Diagnostics.ProcessStartInfo
    $start.FileName = "$env:SystemRoot\System32\cmd.exe"
    $start.Arguments = '/d /s /c ""{0}" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "{1}" {2} -Machine "{3}" > "{4}" 2>&1"' -f $script:Shell, (Join-Path $script:CoreRoot 'vitra-core.ps1'), ($Arguments -join ' '), (Join-Path $Root 'machine'), (Join-Path $Root "$Name.txt")
    $start.UseShellExecute = $false
    $start.EnvironmentVariables['VITRA_STATE'] = Join-Path $Root 'state'
    $start.EnvironmentVariables['VITRA_HOME'] = Join-Path $Root 'home'
    $start.EnvironmentVariables['VITRA_FAKE_LOG'] = Join-Path $Root 'log.txt'
    $start.EnvironmentVariables['Path'] = (Join-Path $Root 'bin') + ';' + $env:Path
    foreach ($key in $Environment.Keys) { $start.EnvironmentVariables[$key] = $Environment[$key] }

    return [Diagnostics.Process]::Start($start)
}

# End the runs of Start-Vitra. A run that does not end is a failure, not a hang.
function Wait-Vitra {
    param([Diagnostics.Process[]]$Runs)
    $late = @($Runs | Where-Object { -not $_.WaitForExit(120000) })
    foreach ($run in $late) { & "$env:SystemRoot\System32\taskkill.exe" /t /f /pid $run.Id | Out-Null }
    if ($late.Count -gt 0) { throw "$($late.Count) of $($Runs.Count) runs did not end within 120 s." }
}

# Wait until a file that another process writes has a text.
function Wait-TestText {
    param([string]$Path, [string]$Pattern)

    for ($try = 0; $try -lt 240; $try++) {
        $text = ''
        if (Test-Path -LiteralPath $Path) { try { $text = Read-VitraTestShared $Path } catch [IO.IOException] { $text = '' } }
        if ($text -match $Pattern) { return }
        Start-Sleep -Milliseconds 250
    }

    throw "'$Path' has no /$Pattern/ after 60 s. It has:`n$text"
}

function Read-VitraTestShared {
    param([string]$Path)
    $reader = New-Object IO.StreamReader([IO.File]::Open($Path, 'Open', 'Read', 'ReadWrite'))
    try { return $reader.ReadToEnd() } finally { $reader.Dispose() }
}

function Assert-Success {
    param($Result)
    if ($Result.ExitCode -ne 0) { throw "Exit code $($Result.ExitCode). Output:`n$($Result.Output)" }
}

function Assert-Failure {
    param($Result, [string]$Pattern)
    if ($Result.ExitCode -eq 0) { throw "Expected a failure. Output:`n$($Result.Output)" }
    if ($Result.Output -notmatch $Pattern) { Assert-ErrorMatch $Result.Output $Pattern }
}

# Build and return the artifact directory.
function Invoke-TestBuild {
    param([string]$Root)
    $result = Invoke-Vitra -Root $Root -Arguments @('build')
    Assert-Success $result
    $path = @($result.Output -split "`r?`n" | Where-Object { $_.Trim() })[-1].Trim()
    Assert-True (Test-Path -LiteralPath (Join-Path $path 'receipt.json')) "No artifact at '$path'."
    return $path
}

function Read-TestText {
    param([string]$Path)
    return [System.IO.File]::ReadAllText($Path)
}

# Write a zip file of entry name -> text, as a nupkg is.
function New-TestZip {
    param([string]$Path, [System.Collections.IDictionary]$Entries)
    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $parent = Split-Path -Parent $Path
    if (-not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
    if (Test-Path -LiteralPath $Path) { Remove-Item -LiteralPath $Path -Force }
    $zip = [System.IO.Compression.ZipFile]::Open($Path, [System.IO.Compression.ZipArchiveMode]::Create)

    try {
        foreach ($name in $Entries.Keys) {
            $writer = New-Object System.IO.StreamWriter($zip.CreateEntry($name).Open())
            try { $writer.Write([string]$Entries[$name]) } finally { $writer.Dispose() }
        }
    } finally {
        $zip.Dispose()
    }
}

# Add a fake module package to a local gallery at <Gallery>\<Id>\<File>.nupkg.
# Each part of the nuspec and the manifest can be replaced.
function New-TestModulePackage {
    param(
        [string]$Gallery,
        [string]$Id,
        [string]$Version,
        [string]$File = $Version,
        [string]$NuspecId = $Id,
        [string]$NuspecVersion = $Version,
        [string]$ModuleVersion = $Version,
        [string]$ManifestLines = '',
        [string]$Dependencies = '',
        [string]$License = '',
        [string]$Manifest,
        [System.Collections.IDictionary]$Extra = @{},
        [switch]$NoManifest
    )

    $metadata = "    <id>$NuspecId</id>`n    <version>$NuspecVersion</version>`n    <authors>test</authors>`n"
    if ($License) { $metadata += "    <requireLicenseAcceptance>$License</requireLicenseAcceptance>`n" }
    if ($Dependencies) { $metadata += "    <dependencies>$Dependencies</dependencies>`n" }

    $entries = [ordered]@{
        '_rels/.rels'                                        = '<Relationships />'
        "$NuspecId.nuspec"                                   = "<?xml version=`"1.0`" encoding=`"utf-8`"?>`n<package xmlns=`"http://schemas.microsoft.com/packaging/2011/08/nuspec.xsd`">`n  <metadata>`n$metadata  </metadata>`n</package>`n"
        "$NuspecId.psm1"                                     = "function Get-$($NuspecId -replace '[^A-Za-z0-9]', '') { '$ModuleVersion' }`n"
        '[Content_Types].xml'                                = '<Types />'
        'package/services/metadata/core-properties/x.psmdcp' = '<coreProperties />'
    }

    if (-not $NoManifest) {
        if (-not $PSBoundParameters.ContainsKey('Manifest')) {
            $Manifest = "@{`n    ModuleVersion = '$ModuleVersion'`n    RootModule = '$NuspecId.psm1'`n$ManifestLines`n}`n"
        }

        $entries["$NuspecId.psd1"] = $Manifest
    }

    foreach ($name in $Extra.Keys) { $entries[$name] = $Extra[$name] }
    $path = Join-Path (Join-Path $Gallery $Id) "$File.nupkg"
    New-TestZip -Path $path -Entries $entries
    return $path
}

# A local GitHub stand-in on http://localhost:<port>/ in its own runspace.
# Routes map a request path to a JSON string or to archive bytes; other paths
# answer 404. Every request path lands in Log, and in Authorized when the
# request had an Authorization header. @{ Location } redirects.
function Start-TestWeb {
    param([hashtable]$Routes)
    $probe = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
    $probe.Start()
    $port = ([Net.IPEndPoint]$probe.LocalEndpoint).Port
    $probe.Stop()
    $listener = [Net.HttpListener]::new()
    $listener.Prefixes.Add("http://localhost:$port/")
    $listener.Start()
    $log = [Collections.Concurrent.ConcurrentQueue[string]]::new()
    $authorized = [Collections.Concurrent.ConcurrentQueue[string]]::new()
    $shared = [hashtable]::Synchronized($Routes)
    $runner = [PowerShell]::Create()

    [void]$runner.AddScript({
            param($Listener, $Routes, $Log, $Authorized)

            while ($Listener.IsListening) {
                try { $context = $Listener.GetContext() } catch { break }
                $path = $context.Request.Url.AbsolutePath
                $Log.Enqueue($path)
                if ($context.Request.Headers['Authorization']) { $Authorized.Enqueue($path) }
                $body = $Routes[$path]
                $response = $context.Response

                if ($null -eq $body) {
                    # GitHub answers 422 for a commit, branch or tag that does not exist.
                    $response.StatusCode = 404
                    if ($path -like '/repos/*/commits/*') { $response.StatusCode = 422 }
                    $bytes = [Text.Encoding]::UTF8.GetBytes('{"message":"Not Found"}')
                } elseif ($body -is [hashtable] -and $body['Times'] -gt 0) {
                    # @{ Times; Status } answers with the status that many times.
                    # @{ Times; Stall } sends half of an answer, then nothing for
                    # that many seconds. After that, Body is the answer.
                    $body['Times']--

                    if ($body['Stall']) {
                        $response.ContentLength64 = 2
                        $response.OutputStream.Write([byte[]](120), 0, 1)
                        $response.OutputStream.Flush()
                        Start-Sleep -Seconds $body['Stall']
                        try { $response.Abort() } catch { }
                        continue
                    }

                    $response.StatusCode = $body['Status']
                    $bytes = [Text.Encoding]::UTF8.GetBytes('{"message":"busy"}')
                } elseif ($body -is [hashtable] -and $body['Location']) {
                    $response.StatusCode = 302
                    if ($body['Location'].Trim()) { $response.RedirectLocation = $body['Location'] }
                    $bytes = [byte[]]@()
                } elseif ($body -is [hashtable]) {
                    $bytes = [Text.Encoding]::UTF8.GetBytes([string]$body['Body'])
                } elseif ($body -is [byte[]]) {
                    $bytes = $body
                } else {
                    $bytes = [Text.Encoding]::UTF8.GetBytes([string]$body)
                }

                $response.ContentLength64 = $bytes.Length
                $response.OutputStream.Write($bytes, 0, $bytes.Length)
                $response.Close()
            }
        }).AddArgument($listener).AddArgument($shared).AddArgument($log).AddArgument($authorized)

    $handle = $runner.BeginInvoke()
    $url = "http://localhost:$port"

    return @{
        Url         = $url
        Routes      = $shared
        Log         = $log
        Authorized  = $authorized
        Listener    = $listener
        Runner      = $runner
        Handle      = $handle
        Environment = @{ VITRA_GITHUB_API = $url; VITRA_GITHUB_ARCHIVE = $url }
    }
}

function Stop-TestWeb {
    param($Web)
    $Web.Listener.Stop()
    $Web.Listener.Close()
    $Web.Runner.Dispose()
}

# A tar.gz of the working-tree core under one top directory, and its hash.
function New-TestCoreArchive {
    param([string]$Extra = '')
    $root = Join-Path $script:TempRoot ('core-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
    $top = Join-Path $root 'vitra-fixture'
    New-Item -ItemType Directory -Force -Path $top | Out-Null

    foreach ($item in Get-ChildItem -LiteralPath $script:CoreRoot -Force) {
        if (@('.git', '.blueprints') -contains $item.Name) { continue }
        Copy-Item -LiteralPath $item.FullName -Destination $top -Recurse -Force
    }

    if ($Extra) { Set-TestFile (Join-Path $top 'extra.txt') $Extra }
    $archive = Join-Path $root 'core.tar.gz'
    & (Join-Path ([Environment]::SystemDirectory) 'tar.exe') -czf $archive -C $root 'vitra-fixture'
    if ($LASTEXITCODE -ne 0) { throw "tar failed with exit code $LASTEXITCODE." }

    return @{
        Bytes  = [IO.File]::ReadAllBytes($archive)
        Sha256 = (Get-FileHash -Algorithm SHA256 -LiteralPath $archive).Hash.ToLowerInvariant()
    }
}

# A winget export file in which every declared package is installed, except
# -Without, at its declared version, 1.0 or the one of -Versions.
function New-TestInstalledExport {
    param([string]$Root, [string[]]$Without = @(), [hashtable]$Versions = @{})
    . (Join-Path $script:CoreRoot 'lib\common.ps1')
    . (Join-Path $script:CoreRoot 'lib\configuration.ps1')
    $config = Resolve-VitraConfiguration -CoreRoot $script:CoreRoot -MachineRoot (Join-Path $Root 'machine')
    $sources = @{}

    foreach ($id in $config['Packages'].Keys) {
        if ($Without -contains $id) { continue }
        $package = $config['Packages'][$id]
        $source = 'winget'
        if ($package.ContainsKey('Source')) { $source = $package['Source'] }
        $version = '1.0'
        if ($package.ContainsKey('Version') -and $package['Version']) { $version = $package['Version'] }
        if ($Versions.ContainsKey($id)) { $version = $Versions[$id] }
        if (-not $sources.ContainsKey($source)) { $sources[$source] = @() }
        $sources[$source] += @{ PackageIdentifier = $id; Version = $version }
    }

    $document = @{ Sources = @($sources.Keys | ForEach-Object { @{ SourceDetails = @{ Name = $_ }; Packages = $sources[$_] } }) }
    $path = Join-Path $Root 'installed-export.json'
    [IO.File]::WriteAllText($path, (ConvertTo-Json -InputObject $document -Depth 6))
    return $path
}

# A 'winget upgrade' table, with translated headings as on a localized host.
function New-TestUpgradeTable {
    param([string]$Root, [string[]]$Ids)
    $lines = @('Nom              ID               Version  Disponible Source', ('-' * 60))
    $lines += @($Ids | ForEach-Object { "Some program     $_   1.0      1.1        winget" })
    $path = Join-Path $Root 'upgrades.txt'
    Set-TestFile $path (($lines + "$($Ids.Count) mises a niveau disponibles.") -join "`n")
    return $path
}

# The package ids of the document that 'winget configure' got, or none.
function Get-TestConfiguredIds {
    param([string]$Root)
    $path = Join-Path $Root 'log.txt.configure'
    if (-not (Test-Path -LiteralPath $path)) { return '' }
    $ids = @([regex]::Matches((Read-TestText $path), "(?m)^      id: '(.+)'") | ForEach-Object { $_.Groups[1].Value })
    Remove-Item -LiteralPath $path
    return ($ids -join ' ')
}
