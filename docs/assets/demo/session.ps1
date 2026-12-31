#Requires -Version 7.0
# Recording session. Each tape dot-sources this file in its hidden first line.
# It starts the transcript and writes the exit status of each typed command.
if (Get-Module PSReadLine) {
    # The default parameter color is too dim on the TokyoNight background.
    Set-PSReadLineOption -PredictionSource None -Colors @{ Parameter = "`e[39m"; Operator = "`e[39m" }
}

$global:VitraDemoStatus = $env:VITRA_DEMO_STATUS
$global:VitraDemoLast = 1
$last = Get-History -Count 1
if ($last) { $global:VitraDemoLast = $last.Id + 1 }

function global:prompt {
    $ok = $?
    $code = $global:LASTEXITCODE
    $item = Get-History -Count 1

    if ($item -and $item.Id -gt $global:VitraDemoLast) {
        $global:VitraDemoLast = $item.Id
        $status = 0

        if ($code) {
            $status = $code
        } elseif (-not $ok) {
            $status = 1
        }

        if ($global:VitraDemoStatus) { [IO.File]::AppendAllText($global:VitraDemoStatus, "$($item.CommandLine)`t$status`n") }
    }

    $global:LASTEXITCODE = 0
    return '$ '
}

# The hidden last line of each tape. Its own status is not recorded.
function global:Stop-VitraDemoSession {
    $global:VitraDemoStatus = $null
    Stop-Transcript | Out-Null
}

Start-Transcript -LiteralPath $env:VITRA_DEMO_TRANSCRIPT -Append -UseMinimalHeader | Out-Null
if (-not [Console]::IsOutputRedirected) { Clear-Host }
