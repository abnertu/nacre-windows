# The styles and the color decision. A child process of the suite never has a
# terminal, so these tests call the functions with a terminal that they declare.

# Run $Body with the environment $Environment, and return each call of
# Write-Host as @{ Message; Color }.
function Get-TestHostCalls {
    param([hashtable]$Environment = @{}, [bool]$Terminal = $true, [scriptblock]$Body)
    . (Join-Path (Join-Path $script:CoreRoot 'lib') 'output.ps1')
    $calls = [System.Collections.Generic.List[hashtable]]::new()

    function Test-VitraTerminal { param([switch]$ErrorStream) return $Terminal }

    function Write-Host {
        param($Message, $ForegroundColor, [switch]$NoNewline)
        $calls.Add(@{ Message = [string]$Message; Color = [string]$ForegroundColor })
    }

    $variables = @{ NO_COLOR = $null; CI = $null; TERM = $null }
    foreach ($name in $Environment.Keys) { $variables[$name] = $Environment[$name] }
    $saved = @{}

    # [NullString] deletes a variable. PowerShell passes $null as an empty text.
    foreach ($name in $variables.Keys) {
        $saved[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
        $value = [NullString]::Value
        if ($variables[$name]) { $value = $variables[$name] }
        [Environment]::SetEnvironmentVariable($name, $value, 'Process')
    }

    try {
        . $Body
    } finally {
        foreach ($name in $saved.Keys) {
            $value = [NullString]::Value
            if ($saved[$name]) { $value = $saved[$name] }
            [Environment]::SetEnvironmentVariable($name, $value, 'Process')
        }
    }

    return , $calls
}

Test 'a line takes a color only on a terminal without NO_COLOR, CI or a dumb TERM' {
    $line = { Write-VitraLine -Text 'ok' -Style Good -Rest ' packages' }
    $colored = Get-TestHostCalls -Body $line
    Assert-True ($colored.Count -eq 2 -and $colored[0].Color -eq 'DarkGreen' -and -not $colored[1].Color) 'A terminal did not color the styled part alone.'
    Assert-True ($colored[0].Message -ceq 'ok' -and $colored[1].Message -ceq ' packages') 'The colored line has another text.'

    $plain = [ordered]@{
        'no terminal' = @{ Terminal = $false }
        'NO_COLOR'    = @{ Environment = @{ NO_COLOR = '1' } }
        'CI'          = @{ Environment = @{ CI = 'true' } }
        'a dumb TERM' = @{ Environment = @{ TERM = 'dumb' } }
    }

    foreach ($name in $plain.Keys) {
        $arguments = $plain[$name]
        $calls = Get-TestHostCalls @arguments -Body $line
        Assert-True ($calls.Count -eq 1 -and -not $calls[0].Color -and $calls[0].Message -ceq 'ok packages') "With $name, the line is not one call without a color."
    }

    Assert-True ((Get-TestHostCalls -Environment @{ TERM = 'xterm-256color' } -Body $line)[0].Color -eq 'DarkGreen') 'A TERM that is not dumb turned the color off.'
}

Test 'a plan line has the style of its marker, and the summary counts the lines' {
    $calls = Get-TestHostCalls -Body {
        $plan = New-VitraPlan
        Add-VitraChange $plan '+' 'package A'
        Add-VitraChange $plan '~' 'package B'
        Add-VitraChange $plan '=' 'package C'
        Add-VitraChange $plan '-' 'a note'
        Add-VitraChange $plan '!' 'a conflict'
        Write-VitraPlanSummary $plan
        Assert-Throws { Add-VitraChange $plan '*' 'x' } 'no marker'
    }

    $lines = @($calls | ForEach-Object { "$($_.Message) [$($_.Color)]" }) -join "`n"
    $expected = "+ package A [DarkGreen]`n~ package B [DarkYellow]`n- a note [Yellow]`n! a conflict [Red]`nPlan: 2 changes, 1 unchanged, 1 conflict that stops switch. []"
    Assert-True ($lines -ceq $expected) "The plan printed:`n$lines"
}
