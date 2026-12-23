# The help command of the core entry point.

Test 'help documents each command and shows no source comment' {
    $root = New-TestRoot
    $script = Join-Path $script:CoreRoot 'nacre-windows.ps1'
    $result = Invoke-TestScript -Root $root -Script $script -Arguments @('help')
    Assert-Success $result
    $unknown = (Invoke-TestScript -Root $root -Script $script -Arguments @('nope')).Output -replace '[\s|]', ''
    $commands = [regex]::Match($unknown, 'Commands:([a-z,]+)\.').Groups[1].Value -split ','
    Assert-True ($commands.Count -ge 10) "The error lists the commands '$commands'."
    foreach ($command in $commands) { Assert-Match $result.Output "(?m)^  $command\b" }
    Assert-Match $result.Output '(?m)^  upgrade self '
    Assert-Match $result.Output '-OverrideCore'
    Assert-NoMatch $result.Output '(?m)^\s*#|Requires|PowerShell 7 read'
}
