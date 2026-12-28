<#
.SYNOPSIS
    Print the path of a program that tools.psd1 pins.
.DESCRIPTION
    Downloads the archive once, checks it against the pin, and keeps the
    program in the temporary directory. Several runs at the same time work.
.EXAMPLE
    & (./scripts/get-tool.ps1 rumdl) --version
#>

# Get-Help reads no help block that follows a #Requires line.
#Requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true, Position = 0)]
    [string]$Name
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$pin = (Import-PowerShellDataFile -LiteralPath (Join-Path $PSScriptRoot 'tools.psd1'))[$Name]
if (-not $pin) { throw "tools.psd1 has no '$Name'." }

$directory = Join-Path ([IO.Path]::GetTempPath()) "nacre-windows-tools-$($pin.Sha256)"
$program = Join-Path $directory "$Name.exe"

if (-not (Test-Path -LiteralPath $program)) {
    $temporary = $directory + '.tmp-' + [guid]::NewGuid().ToString('N')
    New-Item -ItemType Directory -Path $temporary | Out-Null

    try {
        $archive = Join-Path $temporary 'archive'
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        Invoke-WebRequest -UseBasicParsing -Uri $pin.Url -OutFile $archive
        $hash = (Get-FileHash -LiteralPath $archive).Hash
        if ($hash -ne $pin.Sha256) { throw "The archive of $Name has the checksum $hash, not the pinned one." }

        # Git Bash puts the tar of GNU first on PATH, which reads 'C:' as a host.
        & (Join-Path ([Environment]::SystemDirectory) 'tar.exe') -xf $archive -C $temporary "$Name.exe"
        if ($LASTEXITCODE -ne 0) { throw "tar failed for $Name with exit code $LASTEXITCODE." }

        # Another run can finish first.
        try { [IO.Directory]::Move($temporary, $directory) } catch { if (-not (Test-Path -LiteralPath $program)) { throw } }
    } finally {
        if (Test-Path -LiteralPath $temporary) { Remove-Item -LiteralPath $temporary -Recurse -Force }
    }
}

Write-Output $program
