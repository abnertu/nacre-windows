<#
.SYNOPSIS
    Record the demo GIF in Windows Sandbox and publish it.
.DESCRIPTION
    Refuses a worktree with changes and a commit that is not on main of the
    GitHub repository. Then it clones the commit, starts Windows Sandbox and
    waits for sandbox-setup.ps1, which runs record.ps1 there and shuts Sandbox
    down. So each change of the recording is gone.

    It replaces docs/assets/demo.gif only when each gate accepted the
    recording, in Sandbox and here. The output directory stays in the
    temporary directory of the user. It can hold account identifiers, so do not
    publish its logs.

    This script installs nothing on the host. It needs the Windows Sandbox
    feature.
.EXAMPLE
    pwsh -NoProfile -File docs/assets/demo/record-in-sandbox.ps1
.EXAMPLE
    pwsh -NoProfile -File docs/assets/demo/record-in-sandbox.ps1 -Rehearse
#>

# Get-Help reads no help block that follows a #Requires line.
#Requires -Version 7.0
[CmdletBinding()]
param(
    # Record a commit of any pushed branch, and publish nothing.
    [switch]$Rehearse,

    # The download cache. Each run checks each file against tools.psd1.
    [string]$Tools = (Join-Path ([IO.Path]::GetTempPath()) 'nacre-windows-demo-tools'),

    [ValidateRange(1, 120)]
    [int]$TimeoutMinutes = 30
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$account = 'abnertu'
$url = "https://github.com/$account/nacre-windows"
$core = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..\..\..')).Path
$gif = Join-Path $core 'docs\assets\demo.gif'
$sandbox = Join-Path $env:SystemRoot 'System32\WindowsSandbox.exe'

function Invoke-Git {
    param([string[]]$Arguments)
    $output = @(& git -C $core @Arguments)
    if ($LASTEXITCODE -ne 0) { throw "git $($Arguments -join ' ') failed with exit code $LASTEXITCODE." }
    return $output
}

function Test-SandboxOpen {
    return [bool](Get-Process -Name 'WindowsSandbox*', 'vmmemWindowsSandbox' -ErrorAction SilentlyContinue)
}

# sandbox-setup.ps1 shuts Sandbox down. Do not kill a Sandbox that stays open:
# its virtual machine then runs on, and the next Sandbox skips its command.
function Wait-SandboxExit {
    param([int]$Seconds)
    $deadline = (Get-Date).AddSeconds($Seconds)
    while ((Test-SandboxOpen) -and (Get-Date) -lt $deadline) { Start-Sleep -Seconds 1 }
    if (Test-SandboxOpen) { throw "Windows Sandbox is still open. Close its window. Output: $out" }
}

# Refusals, before any change.
$dirty = @(Invoke-Git @('status', '--porcelain'))
if ($dirty.Count -gt 0) { throw "The worktree has changes: $($dirty -join '; ')" }
$rev = [string](Invoke-Git @('rev-parse', 'HEAD'))

if ($Rehearse) {
    # The demo machine downloads the core from this address.
    & curl.exe -fsSL --head -o NUL "$url/archive/$rev.tar.gz"
    if ($LASTEXITCODE -ne 0) { throw "GitHub does not serve the commit $rev. Push it to a branch." }
} else {
    # Ask GitHub, because the origin of a clone can be a local directory.
    Invoke-Git @('fetch', '--quiet', $url, 'main') | Out-Null
    & git -C $core merge-base --is-ancestor $rev FETCH_HEAD
    if ($LASTEXITCODE -ne 0) { throw "The commit $rev is not on main of $url. Push it, or use -Rehearse." }
}

if (-not (Test-Path -LiteralPath $sandbox)) { throw 'Windows Sandbox is not enabled. Enable the feature Containers-DisposableClientVM.' }
if (Test-SandboxOpen) { throw 'Windows Sandbox is already open. Close it first, because only one can run.' }

New-Item -ItemType Directory -Force -Path $Tools | Out-Null
$Tools = (Resolve-Path -LiteralPath $Tools).Path
$pins = Import-PowerShellDataFile -LiteralPath (Join-Path $PSScriptRoot 'tools.psd1')

foreach ($name in $pins.Keys) {
    $file = Join-Path $Tools $name
    $pinned = $pins[$name].Sha256
    if ((Test-Path -LiteralPath $file) -and (Get-FileHash -LiteralPath $file).Hash -eq $pinned) { continue }
    Write-Host "Download $name"
    & curl.exe -fsSL --retry 2 -o $file $pins[$name].Url
    if ($LASTEXITCODE -ne 0) { throw "The download of $name failed with exit code $LASTEXITCODE." }
    $hash = (Get-FileHash -LiteralPath $file).Hash
    if ($hash -ne $pinned) { throw "$name has the checksum $hash." }
}

$work = Join-Path ([IO.Path]::GetTempPath()) ('nacre-windows-demo-' + [guid]::NewGuid().ToString('N'))
$in = Join-Path $work 'in'
$out = Join-Path $work 'out'
New-Item -ItemType Directory -Path $in, $out | Out-Null
& git clone --quiet --no-hardlinks --no-checkout $core (Join-Path $in 'core')
if ($LASTEXITCODE -ne 0) { throw "git clone failed with exit code $LASTEXITCODE." }
& git -C (Join-Path $in 'core') -c core.autocrlf=false -c advice.detachedHead=false checkout --quiet $rev
if ($LASTEXITCODE -ne 0) { throw "git checkout failed with exit code $LASTEXITCODE." }
# The clone names its source directory, which is a path of this workstation.
& git -C (Join-Path $in 'core') remote set-url origin $url
if ($LASTEXITCODE -ne 0) { throw "git remote failed with exit code $LASTEXITCODE." }
[IO.File]::WriteAllText((Join-Path $in 'job.json'), (@{ Rev = $rev; Account = $account } | ConvertTo-Json))

$maps = foreach ($map in @(@($in, 'C:\demo\in', 'true'), @($Tools, 'C:\demo\tools', 'true'), @($out, 'C:\demo\out', 'false'))) {
    $directory = [Security.SecurityElement]::Escape($map[0])
    "    <MappedFolder><HostFolder>$directory</HostFolder><SandboxFolder>$($map[1])</SandboxFolder><ReadOnly>$($map[2])</ReadOnly></MappedFolder>"
}

$configuration = @"
<Configuration>
  <VGpu>Disable</VGpu>
  <ClipboardRedirection>Disable</ClipboardRedirection>
  <AudioInput>Disable</AudioInput>
  <MemoryInMB>8192</MemoryInMB>
  <MappedFolders>
$($maps -join "`n")
  </MappedFolders>
  <LogonCommand>
    <Command>powershell.exe -NoProfile -ExecutionPolicy Bypass -File C:\demo\in\core\docs\assets\demo\sandbox-setup.ps1 -In C:\demo\in -Tools C:\demo\tools -Out C:\demo\out</Command>
  </LogonCommand>
</Configuration>
"@

$document = Join-Path $work 'demo.wsb'
[IO.File]::WriteAllText($document, $configuration)
Write-Host "Record $rev in Windows Sandbox. Output: $out"

try {
    Start-Process -FilePath $sandbox -ArgumentList "`"$document`""
    $start = Get-Date
    $finished = Join-Path $out 'finished'

    while (-not (Test-Path -LiteralPath $finished)) {
        $elapsed = (Get-Date) - $start
        if ($elapsed.TotalMinutes -ge $TimeoutMinutes) { throw "The recording did not finish in $TimeoutMinutes minutes. Close the window of Windows Sandbox and see $out." }

        if ($elapsed.TotalSeconds -ge 180 -and -not (Test-Path -LiteralPath (Join-Path $out 'sandbox.log'))) {
            throw 'Windows Sandbox did not run the setup within 180 s.'
        }

        if ($elapsed.TotalSeconds -ge 30 -and -not (Test-SandboxOpen)) { throw "Windows Sandbox closed before the recording finished. See $out." }
        Start-Sleep -Seconds 2
    }

    Wait-SandboxExit -Seconds 120
} finally {
    # A clone that stays is no reason to reject a recording.
    try {
        if (Test-SandboxOpen) { throw 'Windows Sandbox is still open and maps it.' }
        Remove-Item -LiteralPath $in -Recurse -Force
    } catch {
        Write-Warning "The clone stays in '$in': $($_.Exception.Message) Delete it later."
    }
}

foreach ($name in @('sandbox.log', 'verify.txt')) {
    $file = Join-Path $out $name
    if (Test-Path -LiteralPath $file) { Get-Content -LiteralPath $file | Out-Host }
}

# record.ps1 writes accepted.json only after each of its gates passed.
$acceptedPath = Join-Path $out 'accepted.json'
if (-not (Test-Path -LiteralPath $acceptedPath)) { throw "The recorder accepted no recording. See $out." }
$accepted = [IO.File]::ReadAllText($acceptedPath) | ConvertFrom-Json
$recorded = Join-Path $out 'demo.gif'

if ($accepted.Rev -ne $rev -or -not (Test-Path -LiteralPath $recorded) -or (Get-FileHash -LiteralPath $recorded).Hash -ne $accepted.Sha256) {
    throw "accepted.json does not match the recording. See $out."
}

# Host identifier gate. Sandbox does not know the account and the hostname of
# this workstation. Name the kind of a hit only, never its value.
# A public account name alone is no hit, because it is part of the repository
# address. The profile directory can have another name than the account.
$names = @($env:USERNAME, (Split-Path -Leaf $HOME)) | Sort-Object -Unique | ForEach-Object { [regex]::Escape($_) }
$user = "(?:$($names -join '|'))"

$patterns = [ordered]@{
    'the home path'    = "[\\/]Users[\\/]$user\b|" + [regex]::Escape($HOME) + '\b'
    'the account name' = "\b$user@|\\$user\b"
    'the hostname'     = "\b$([regex]::Escape($env:COMPUTERNAME))\b"
}

$hits = @(foreach ($file in Get-ChildItem -LiteralPath $out -Recurse -File | Where-Object { $_.Extension -ne '.gif' }) {
        $text = [IO.File]::ReadAllText($file.FullName)

        foreach ($kind in $patterns.Keys) {
            if ($text -match $patterns[$kind]) { "$([IO.Path]::GetRelativePath($out, $file.FullName)) holds $kind of this workstation" }
        }
    })

if ($hits.Count -gt 0) { throw "Identifier gate: $($hits -join '; ')." }

if ($Rehearse) {
    Write-Host "Rehearsal accepted, nothing published: $recorded"
} else {
    Copy-Item -LiteralPath $recorded -Destination $gif -Force
    Write-Host "Published docs/assets/demo.gif. Write 'Recorded from commit $rev.' in the commit body."
}
