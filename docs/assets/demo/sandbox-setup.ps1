<#
.SYNOPSIS
    Prepare Windows Sandbox and run record.ps1 in it.
.DESCRIPTION
    The logon command of the Sandbox that record-in-sandbox.ps1 starts. It
    installs the tools of tools.psd1, sets the display language to English and
    runs the recorder. It writes sandbox.log and, last, the file 'finished'
    to the output directory. Then it shuts Sandbox down.
#>

# Get-Help reads no help block that follows a #Requires line. Sandbox has only
# Windows PowerShell at logon.
#Requires -Version 5.1
[CmdletBinding()]
param(
    # The mapped read-only directory with core and job.json.
    [Parameter(Mandatory = $true)]
    [string]$In,

    # The mapped read-only directory with the files of tools.psd1.
    [Parameter(Mandatory = $true)]
    [string]$Tools,

    [Parameter(Mandatory = $true)]
    [string]$Out
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
& (Join-Path $PSScriptRoot 'assert-sandbox.ps1')

$ProgressPreference = 'SilentlyContinue'
$clock = [Diagnostics.Stopwatch]::StartNew()
$log = Join-Path $Out 'sandbox.log'

function Write-Log {
    param([string]$Text)
    $line = '{0,5:0} s  {1}' -f $clock.Elapsed.TotalSeconds, $Text
    [IO.File]::AppendAllText($log, "$line`r`n")
    Write-Host $line
}

try {
    $pins = Import-PowerShellDataFile -LiteralPath (Join-Path $PSScriptRoot 'tools.psd1')

    Write-Log 'extract the tools'

    foreach ($name in $pins.Keys) {
        if (-not $pins[$name].ContainsKey('Directory')) { continue }
        $target = Join-Path 'C:\tools' $pins[$name].Directory
        New-Item -ItemType Directory -Force -Path $target | Out-Null
        & tar.exe -xf (Join-Path $Tools $name) -C $target
        if ($LASTEXITCODE -ne 0) { throw "tar failed for $name with exit code $LASTEXITCODE." }
    }

    # A new shell, such as each VHS scene, reads the persistent PATH.
    $executables = @(Get-ChildItem -LiteralPath 'C:\tools\vhs', 'C:\tools\ffmpeg' -Recurse -File | Where-Object { @('vhs.exe', 'ffmpeg.exe') -contains $_.Name })
    $directories = @('C:\tools\pwsh', 'C:\tools\git\cmd') + @($executables | ForEach-Object { $_.DirectoryName })
    $path = [Environment]::GetEnvironmentVariable('Path', 'Machine').TrimEnd(';') + ';' + ($directories -join ';')
    [Environment]::SetEnvironmentVariable('Path', $path, 'Machine')
    $env:Path = $path + ';' + [Environment]::GetEnvironmentVariable('Path', 'User')

    # Sandbox takes the display language of the host. Each process that starts
    # after this block writes English.
    Write-Log 'set the display language'
    Set-WinUserLanguageList -LanguageList 'en-US' -Force -WarningAction SilentlyContinue
    Set-WinUILanguageOverride -Language 'en-US'
    Set-Culture -CultureInfo 'en-US'
    Set-ItemProperty -LiteralPath 'HKCU:\Control Panel\Desktop' -Name 'PreferredUILanguages' -Value ([string[]]@('en-US')) -Type MultiString

    # Sandbox has no WinGet and no Store.
    Write-Log 'install WinGet'

    $package = @{
        PackagePath           = Join-Path $Tools 'winget.msixbundle'
        LicensePath           = Join-Path $Tools 'winget-license.xml'
        DependencyPackagePath = @(Get-ChildItem -LiteralPath 'C:\tools\winget-dependencies\x64' -File | ForEach-Object { $_.FullName })
    }

    Add-AppxProvisionedPackage -Online @package | Out-Null

    for ($second = 0; $second -lt 60 -and -not (Get-Command -Name 'winget' -ErrorAction SilentlyContinue); $second++) {
        Start-Sleep -Seconds 1
    }

    if (-not (Get-Command -Name 'winget' -ErrorAction SilentlyContinue)) { throw 'winget did not appear within 60 s after its installation.' }

    Write-Log 'install the DSC processor package'
    Add-AppxPackage -Path (Join-Path $Tools 'dsc.msixbundle')

    Write-Log 'install the Visual C++ runtime'
    $process = Start-Process -FilePath (Join-Path $Tools 'vc-redist.exe') -ArgumentList '/quiet', '/norestart' -Wait -PassThru
    # 3010: installed, and a restart is pending.
    if (@(0, 3010) -notcontains $process.ExitCode) { throw "The Visual C++ runtime installer failed with exit code $($process.ExitCode)." }

    # The recorder reads the core from a local copy, because the map is read-only.
    Copy-Item -LiteralPath (Join-Path $In 'core') -Destination 'C:\core' -Recurse
    $job = [IO.File]::ReadAllText((Join-Path $In 'job.json')) | ConvertFrom-Json

    Write-Log 'run the recorder'
    $console = Join-Path $Out 'record.log'
    & cmd.exe /c "pwsh.exe -NoProfile -File C:\core\docs\assets\demo\record.ps1 -Rev $($job.Rev) -Account $($job.Account) -Out `"$Out`" > `"$console`" 2>&1"
    Write-Log "the recorder ended with exit code $LASTEXITCODE"
} catch {
    Write-Log "FAILED: $($_.Exception.Message)"
} finally {
    [IO.File]::WriteAllText((Join-Path $Out 'finished'), '')
    # A shutdown discards Sandbox. Its window would ask the user first.
    & shutdown.exe /s /f /t 0
}
