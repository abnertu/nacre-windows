<#
.SYNOPSIS
    Initialize the WinGet DSC processor before the demo is recorded.
.DESCRIPTION
    Runs 'winget configure show' on the demo artifact. Its first run on a
    host installs the Desired State Configuration package, and it applies no
    package. An attempt that runs longer than -TimeoutSeconds is stopped with
    its process tree. An attempt passes only when winget exits with 0 and
    -Processor exists. After a failed first attempt, the script waits
    -WaitSeconds and runs one more attempt.

    The script appends the output, the exit code and the duration of each
    attempt to -Log. Its last line starts with 'result:' and names the
    outcome. It exits with 0 on success, with the winget exit code, with 124
    after a timeout, with 2 when the processor is absent, or with 127 when no
    winget command exists.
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
    [int]$WaitSeconds = 30,

    # The DSC v3 executable that the Desired State Configuration package
    # puts on the App Execution Alias path. WinGet runs this file.
    # Default: the alias under %LOCALAPPDATA%\Microsoft\WindowsApps.
    [string]$Processor
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if (-not $Processor) {
    $Processor = [Environment]::ExpandEnvironmentVariables('%LOCALAPPDATA%\Microsoft\WindowsApps\Microsoft.DesiredStateConfiguration_8wekyb3d8bbwe\dsc.exe')
}

$attempts = 2
$timedOut = 124
$absent = 2
$missing = 127

function Write-Log {
    param([string[]]$Lines)
    [IO.File]::AppendAllLines($Log, $Lines)
}

# Get-Command follows PATH and PATHEXT, so a fake winget.cmd first on PATH wins.
$winget = Get-Command -Name 'winget' -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1

if (-not $winget) {
    Write-Log @("result: no winget command on PATH, so no attempt ran; exit $missing")
    exit $missing
}

$winget = $winget.Source
$arguments = @('configure', 'show', '-f', $Document, '--disable-interactivity')

# Run one attempt. The output is read line by line while winget runs, so
# a child that outlives winget and holds the pipes cannot take it away.
function Invoke-Attempt {
    param([int]$Number)
    $info = [Diagnostics.ProcessStartInfo]::new($winget)
    foreach ($argument in $arguments) { $info.ArgumentList.Add($argument) }
    $info.UseShellExecute = $false
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    $clock = [Diagnostics.Stopwatch]::StartNew()
    $process = [Diagnostics.Process]::Start($info)
    $readers = @($process.StandardOutput, $process.StandardError)
    $reads = @($readers | ForEach-Object { $_.ReadLineAsync() })
    $output = [Text.StringBuilder]::new()
    $ended = $null
    $result = $null

    while ($true) {
        for ($index = 0; $index -lt $reads.Count; $index++) {
            while ($null -ne $reads[$index] -and $reads[$index].IsCompleted) {
                $line = $reads[$index].Result

                if ($null -eq $line) {
                    $reads[$index] = $null
                } else {
                    [void]$output.AppendLine($line)
                    $reads[$index] = $readers[$index].ReadLineAsync()
                }
            }
        }

        if (@($reads | Where-Object { $null -ne $_ }).Count -eq 0 -and $process.HasExited) { break }

        if ($null -eq $ended) {
            if ($process.HasExited) {
                $ended = $clock.Elapsed.TotalSeconds
            } elseif ($clock.Elapsed.TotalSeconds -ge $TimeoutSeconds) {
                $process.Kill($true)
                $process.WaitForExit($TimeoutSeconds * 1000) | Out-Null
                $result = "timed out after $TimeoutSeconds s, process tree stopped, exit $timedOut"
                $ended = $clock.Elapsed.TotalSeconds
            }
        } elseif ($clock.Elapsed.TotalSeconds - $ended -ge 10) {
            # A stray holder keeps a pipe open. Keep what was read so far.
            [void]$output.AppendLine('(output pipe still open 10 s after winget ended; later output is not read)')
            break
        }

        Start-Sleep -Milliseconds 100
    }

    $clock.Stop()

    if ($result) {
        $code = $timedOut
    } else {
        $code = $process.ExitCode
        $result = "exit $code"

        if ($code -eq 0 -and -not (Test-Path -LiteralPath $Processor)) {
            $code = $absent
            $result = "exit 0, but the DSC processor '$Processor' is absent; exit $code"
        }
    }

    Write-Log @(
        "=== attempt $Number`: $winget $($arguments -join ' ')"
        $output.ToString().TrimEnd()
        ('attempt {0}: {1} after {2:0.0} s' -f $Number, $result, $clock.Elapsed.TotalSeconds)
    )

    return @{ Code = $code; Result = $result }
}

$last = $null

for ($number = 1; $number -le $attempts; $number++) {
    if ($number -gt 1) {
        Write-Log @("waiting $WaitSeconds s before attempt $number")
        Start-Sleep -Seconds $WaitSeconds
    }

    $last = Invoke-Attempt $number
    if ($last.Code -eq 0) { break }
}

if ($last.Code -eq 0) {
    Write-Log @("result: the DSC processor is ready after $number attempt(s)")
} else {
    Write-Log @("result: $attempts attempts failed; the last: $($last.Result)")
}

exit $last.Code
