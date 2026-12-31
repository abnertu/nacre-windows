# Originals: switch -Yes asks nothing, so it first copies each home file that
# it replaces and that is not as Vitra made it.

function Get-TestOriginals {
    param([string]$Root, [string]$Name)
    $directory = Join-Path $Root 'state\originals'
    if (-not (Test-Path -LiteralPath $directory)) { return @() }
    return @(Get-ChildItem -LiteralPath $directory -Recurse -File -Force | Where-Object { $_.Name -eq $Name })
}

Test 'switch -Yes copies a home file that Vitra did not make, and no file that it made' {
    $root = New-TestMachine -WithoutRoleModules -HomeFiles @{ '.vimrc' = "declared`n" }
    $vimrc = Join-Path $root 'home\.vimrc'
    Set-TestFile $vimrc "private-words`n"

    $result = Invoke-Vitra -Root $root -Arguments @('switch', '-Yes')
    Assert-Success $result
    Assert-Match $result.Output '(?m)^Copied each home file that this switch replaces to .*originals.*: ~/\.vimrc'
    Assert-NoMatch $result.Output 'private-words' 'for the content of the file'
    $copies = @(Get-TestOriginals $root '.vimrc')
    Assert-True ($copies.Count -eq 1 -and (Read-TestText $copies[0].FullName) -ceq "private-words`n") 'The copy is not the file.'

    # The fake chezmoi writes no file, so the test writes what the apply would.
    Set-TestFile $vimrc "declared`n"
    Set-TestFile (Join-Path $root 'machine\files\.vimrc') "declared again`n"
    Assert-NoMatch (Invoke-Vitra -Root $root -Arguments @('switch', '-Yes')).Output 'Copied' 'for a file as Vitra made it'
    Assert-True (@(Get-TestOriginals $root '.vimrc').Count -eq 1) 'Switch copied a file that Vitra made.'
}

Test 'switch -Yes changes nothing when it cannot write the copy' {
    $root = New-TestMachine -WithoutRoleModules -HomeFiles @{ '.vimrc' = "declared`n" }
    Set-TestFile (Join-Path $root 'home\.vimrc') "mine`n"
    # A file stands where the directory of the copies belongs.
    Set-TestFile (Join-Path $root 'state\originals') 'x'
    $result = Invoke-Vitra -Root $root -Arguments @('switch', '-Yes')
    Assert-True ($result.ExitCode -ne 0) "Switch went on without the copy. Output:`n$($result.Output)"
    Assert-NoMatch $result.Log 'winget configure|chezmoi apply'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $root 'state\pending.json'))) 'The switch started.'
}
