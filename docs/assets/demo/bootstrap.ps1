<#
.SYNOPSIS
    Initialize the WinGet DSC processor before the demo is recorded.
.DESCRIPTION
    Runs 'winget configure show' on the demo artifact. Its first run on a
    host installs the Desired State Configuration package, and it applies no
    package. An attempt that runs longer than -TimeoutSeconds is stopped with
    its process tree. After a failed first attempt, the script waits
    -WaitSeconds and runs one more attempt.

    The script appends the output, the exit code and the duration of each
    attempt to -Log. It exits with the exit code of the last attempt, or 124
    when that attempt timed out.
.EXAMPLE
    pwsh -NoProfile -File docs/assets/demo/bootstrap.ps1 -Document configuration.winget -Log bootstrap.log
#>
# Get-Help reads no help block that follows a #Requires line.
#Requires -Version 7.0
[CmdletBinding()]
param(
    # The WinGet configuration document of the demo artifact.
    [Parameter(Mandatory = $true)]
    [string]$Document,

    [Parameter(Mandatory = $true)]
    [string]$Log,

    [ValidateRange(1, 3600)]
    [int]$TimeoutSeconds = 240,

    [ValidateRange(0, 600)]
    [int]$WaitSeconds = 30
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$attempts = 2
$timedOut = 124

# Get-Command follows PATH and PATHEXT, so a fake winget.cmd first on PATH wins.
$winget = (Get-Command -Name 'winget' -CommandType Application | Select-Object -First 1).Source
$arguments = @('configure', 'show', '-f', $Document, '--disable-interactivity')

function Write-Log {
    param([string[]]$Lines)
    [IO.File]::AppendAllLines($Log, $Lines)
}

function Invoke-Attempt {
    param([int]$Number)
    $info = [Diagnostics.ProcessStartInfo]::new($winget)
    foreach ($argument in $arguments) { $info.ArgumentList.Add($argument) }
    $info.UseShellExecute = $false
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    $clock = [Diagnostics.Stopwatch]::StartNew()
    $process = [Diagnostics.Process]::Start($info)
    $stdout = $process.StandardOutput.ReadToEndAsync()
    $stderr = $process.StandardError.ReadToEndAsync()

    if ($process.WaitForExit($TimeoutSeconds * 1000)) {
        $process.WaitForExit()
        $code = $process.ExitCode
        $result = "exit $code"
    } else {
        $process.Kill($true)
        $process.WaitForExit()
        $code = $timedOut
        $result = "timed out after $TimeoutSeconds s, process tree stopped, exit $code"
    }

    $clock.Stop()
    # A killed tree closes its pipes. Do not wait forever for a stray holder.
    [void][Threading.Tasks.Task]::WaitAll(@($stdout, $stderr), 10000)
    $output = @()
    if ($stdout.IsCompleted) { $output += $stdout.Result }
    if ($stderr.IsCompleted) { $output += $stderr.Result }

    Write-Log @(
        "=== attempt $Number`: $winget $($arguments -join ' ')"
        ($output -join "`n").TrimEnd()
        ('attempt {0}: {1} after {2:0.0} s' -f $Number, $result, $clock.Elapsed.TotalSeconds)
    )

    return $code
}

$code = 1

for ($number = 1; $number -le $attempts; $number++) {
    if ($number -gt 1) {
        Write-Log @("waiting $WaitSeconds s before attempt $number")
        Start-Sleep -Seconds $WaitSeconds
    }

    $code = Invoke-Attempt $number
    if ($code -eq 0) { break }
}

exit $code
