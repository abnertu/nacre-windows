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
    Assert-Match $result.Output '(?m)^Copied what this switch replaces and Vitra did not make to .*originals.*: ~/\.vimrc'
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
    Assert-Failure $result 'originals'
    Assert-NoMatch $result.Log 'winget configure|chezmoi apply'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $root 'state\pending.json'))) 'The switch started.'
}

Test 'switch without -Yes stops before the packages when nobody can answer chezmoi' {
    $root = New-TestMachine -WithoutRoleModules -HomeFiles @{ '.vimrc' = "declared`n" }
    Set-TestFile (Join-Path $root 'home\.vimrc') "mine`n"
    $status = Join-Path $root 'status.txt'
    Set-TestFile $status "MM .vimrc`n"
    $environment = @{ VITRA_FAKE_CHEZMOI_STATUS = $status }

    Assert-Match (Invoke-Vitra -Root $root -Arguments @('plan') -Environment $environment).Output '(?m)^~ home file ~/\.vimrc \(edited on this host since the last apply; switch asks first'
    $result = Invoke-Vitra -Root $root -Arguments @('switch') -Environment $environment
    Assert-Failure $result '~/\.vimrc is not as Vitra made it'
    Assert-NoMatch $result.Log 'winget configure|chezmoi apply'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $root 'state\pending.json'))) 'The switch started.'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $root 'state\originals'))) 'A switch without -Yes copied a file.'
}

Test 'switch -Yes copies the directory of a source that was there before Vitra' {
    $root = New-TestMachine -WithoutRoleModules
    $own = Join-Path $root 'home\.config\nvim\lua\own.lua'
    Set-TestFile $own "-- mine`n"
    $elsewhere = Join-Path $root 'elsewhere'
    Set-TestFile (Join-Path $elsewhere 'far.lua') "-- far`n"
    New-Item -ItemType Junction -Path (Join-Path $root 'home\.config\nvim\linked') -Target $elsewhere | Out-Null
    # A switch that stopped in its copy left a part of it.
    Set-TestFile (Join-Path $root 'state\originals\20000101T000000000Z.partial\.config\nvim\part.lua') "-- part`n"
    $status = Join-Path $root 'status.txt'
    Set-TestFile $status " M .config/nvim/init.lua`n"
    $environment = @{ VITRA_FAKE_CHEZMOI_STATUS = $status }
    Assert-Match (Invoke-Vitra -Root $root -Arguments @('plan') -Environment $environment).Output '(?m)^~ source Neovim in ~/\.config/nvim \(1 of its entries differ; on this host before Vitra; switch asks first'

    $result = Invoke-Vitra -Root $root -Arguments @('switch', '-Yes') -Environment $environment
    Assert-Success $result
    Assert-Match $result.Output '(?m)^Copied [^\r\n]*~/\.config/nvim'
    $copies = @(Get-TestOriginals $root 'own.lua')
    Assert-True ($copies.Count -eq 1 -and $copies[0].FullName.EndsWith('\.config\nvim\lua\own.lua') -and (Read-TestText $copies[0].FullName) -ceq "-- mine`n") 'The copy is not the directory from before.'
    Assert-Match $result.Output "(?m)^Left out of the copy, because it is a link: '[^']*nvim\\linked'"
    Assert-True (@(Get-TestOriginals $root 'far.lua').Count -eq 0 -and @(Get-TestOriginals $root 'part.lua').Count -eq 0) 'The copy followed a link, or a partial copy stays.'

    # The last switch declared the source, so the directory is the one of Vitra now.
    $result = Invoke-Vitra -Root $root -Arguments @('switch', '-Yes') -Environment $environment
    Assert-NoMatch $result.Output 'Copied' 'for a source directory after its first switch'
    Assert-NoMatch (Invoke-Vitra -Root $root -Arguments @('plan') -Environment $environment).Output 'before Vitra' 'after the first switch'
}

Test 'a switch that fails after the copy makes no second copy' {
    $root = New-TestMachine -WithoutRoleModules -HomeFiles @{ '.vimrc' = "declared`n" }
    Set-TestFile (Join-Path $root 'home\.config\nvim\init.lua') "-- mine`n"
    Set-TestFile (Join-Path $root 'home\.vimrc') "mine`n"

    Assert-Failure (Invoke-Vitra -Root $root -Arguments @('switch', '-Yes') -Environment @{ VITRA_FAKE_WINGET_EXIT = '-2147467259' }) 'exit code'
    Assert-True (@(Get-TestOriginals $root 'init.lua').Count -eq 1 -and @(Get-TestOriginals $root '.vimrc').Count -eq 1) 'The first switch made no copy.'
    Assert-Failure (Invoke-Vitra -Root $root -Arguments @('switch', '-Yes') -Environment @{ VITRA_FAKE_WINGET_EXIT = '-2147467259' }) 'exit code'
    $result = Invoke-Vitra -Root $root -Arguments @('switch', '-Yes')
    Assert-Success $result
    Assert-True (@(Get-TestOriginals $root 'init.lua').Count -eq 1 -and @(Get-TestOriginals $root '.vimrc').Count -eq 1) 'A retry copied again.'
    Assert-NoMatch $result.Output 'Copied' 'for a retry'
}
