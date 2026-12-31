# Withdrawal: a home file or a Development link that Vitra made goes when the
# declaration no longer holds it, and only while the host has it unchanged.
# The fake chezmoi writes no file, so a test writes what an apply would.

Test 'switch deletes a withdrawn home file that is unchanged, and keeps each other file' {
    $files = @{ '.vimrc' = "v`n"; '.config\fixture\gone.txt' = "a`n"; '.config\fixture\edited.txt' = "b`n"; '.config\fixture\LOWER.txt' = "c`n" }
    $root = New-TestMachine -WithoutRoleModules -HomeFiles $files
    Assert-Success (Invoke-Vitra -Root $root -Arguments @('switch', '-Yes'))
    $fixture = Join-Path $root 'home\.config\fixture'
    foreach ($name in $files.Keys) { Set-TestFile (Join-Path $root "home\$name") $files[$name] }
    Set-TestFile (Join-Path $fixture 'edited.txt') "b`nmine`n"
    Set-TestFile (Join-Path $fixture 'neighbor.txt') "n`n"

    # The declaration loses two files, and names a third one in another case.
    foreach ($name in 'gone.txt', 'edited.txt') { Remove-Item -LiteralPath (Join-Path $root "machine\files\.config\fixture\$name") }
    Rename-Item -LiteralPath (Join-Path $root 'machine\files\.config\fixture\LOWER.txt') -NewName 'lower.tmp'
    Rename-Item -LiteralPath (Join-Path $root 'machine\files\.config\fixture\lower.tmp') -NewName 'lower.txt'

    $plan = Invoke-Vitra -Root $root -Arguments @('plan')
    Assert-Success $plan
    Assert-Match $plan.Output '(?m)^~ home file ~/\.config/fixture/gone\.txt \(withdrawn; Vitra deletes it\)'
    Assert-Match $plan.Output '(?m)^- home file ~/\.config/fixture/edited\.txt \(withdrawn, but it was edited on this host; it stays\)'
    Assert-True (Test-Path -LiteralPath (Join-Path $fixture 'gone.txt')) 'Plan deleted a file.'

    $result = Invoke-Vitra -Root $root -Arguments @('switch', '-Yes')
    Assert-Success $result
    Assert-Match $result.Output '(?m)^Deleted ~/\.config/fixture/gone\.txt'
    Assert-Match $result.Output '(?m)^Kept home file ~/\.config/fixture/edited\.txt'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $fixture 'gone.txt'))) 'Switch kept the withdrawn file.'
    Assert-True ((Read-TestText (Join-Path $fixture 'edited.txt')) -ceq "b`nmine`n") 'Switch changed the edited file.'
    foreach ($name in 'neighbor.txt', 'LOWER.txt') { Assert-True (Test-Path -LiteralPath (Join-Path $fixture $name)) "Switch deleted $name." }
    Assert-True (Test-Path -LiteralPath (Join-Path $root 'home\.vimrc')) 'Switch deleted a declared file.'
    Assert-NoMatch (Invoke-Vitra -Root $root -Arguments @('plan')).Output 'gone\.txt' 'after the withdrawal'

    # No later plan names the kept file, so checkhealth does until it goes.
    $note = '(?m)^note  withdrawn ~/\.config/fixture/edited\.txt stays after its withdrawal'
    Assert-NoMatch (Invoke-Vitra -Root $root -Arguments @('plan')).Output 'edited\.txt' 'after the switch'
    Assert-Match (Invoke-Vitra -Root $root -Arguments @('checkhealth')).Output $note
    Remove-Item -LiteralPath (Join-Path $fixture 'edited.txt')
    Assert-NoMatch (Invoke-Vitra -Root $root -Arguments @('checkhealth')).Output 'edited\.txt' 'after the file went'
}

Test 'a failed package stage deletes nothing, and the next switch deletes only what a rollback can write again' {
    $root = New-TestMachine -WithoutRoleModules -HomeFiles @{ '.config\fixture\left.txt' = "a`n"; '.config\fixture\late.txt' = "b`n" }
    Assert-Success (Invoke-Vitra -Root $root -Arguments @('switch', '-Yes'))
    $current = (ConvertFrom-Json (Read-TestText (Join-Path $root 'state\current.json'))).Id
    $left = Join-Path $root 'home\.config\fixture\left.txt'
    $late = Join-Path $root 'home\.config\fixture\late.txt'
    Set-TestFile $left "a`n"
    Set-TestFile $late "b`n"
    foreach ($name in 'left.txt', 'late.txt') { Remove-Item -LiteralPath (Join-Path $root "machine\files\.config\fixture\$name") }

    Assert-Failure (Invoke-Vitra -Root $root -Arguments @('switch', '-Yes') -Environment @{ VITRA_FAKE_WINGET_EXIT = '-2147467259' }) 'exit code'
    Assert-True ((Test-Path -LiteralPath $left) -and (Test-Path -LiteralPath $late)) 'A switch that failed in the package stage deleted a file.'

    # The artifact of the last switch lost its copy of late.txt, so a rollback
    # could not write that file again.
    $copy = @(Get-ChildItem -LiteralPath (Join-Path $root "state\builds\$current\home") -Recurse -File -Force | Where-Object { $_.Name -eq 'late.txt' })
    Assert-True ($copy.Count -eq 1) 'The fixture has no copy of late.txt in the artifact.'
    Remove-Item -LiteralPath $copy[0].FullName
    $result = Invoke-Vitra -Root $root -Arguments @('switch', '-Yes')
    Assert-Success $result
    Assert-True (-not (Test-Path -LiteralPath $left)) 'The switch after the failure kept the withdrawn file.'
    Assert-True (Test-Path -LiteralPath $late) 'Switch deleted a file that no artifact can write again.'
    Assert-Match $result.Output 'late\.txt \(withdrawn, but no earlier artifact holds its content any more; it stays\)'
}

Test 'a withdrawal never deletes below a link' {
    $root = New-TestMachine -WithoutRoleModules -HomeFiles @{ '.config\fixture\deep\below.txt' = "a`n" }
    Assert-Success (Invoke-Vitra -Root $root -Arguments @('switch', '-Yes'))
    # The operator made the directory a link to another place with the same file.
    $elsewhere = Join-Path $root 'elsewhere'
    Set-TestFile (Join-Path $elsewhere 'below.txt') "a`n"
    New-Item -ItemType Directory -Force -Path (Join-Path $root 'home\.config\fixture') | Out-Null
    New-Item -ItemType Junction -Path (Join-Path $root 'home\.config\fixture\deep') -Target $elsewhere | Out-Null
    Remove-Item -LiteralPath (Join-Path $root 'machine\files\.config\fixture\deep\below.txt')

    $result = Invoke-Vitra -Root $root -Arguments @('switch', '-Yes')
    Assert-Success $result
    Assert-True (Test-Path -LiteralPath (Join-Path $elsewhere 'below.txt')) 'The withdrawal deleted a file through a link.'
    Assert-Match $result.Output 'below\.txt \(withdrawn, but [^\r\n]* is a link; it stays\)'
}

Test 'a withdrawal never deletes a directory that took the place of a file' {
    $root = New-TestMachine -WithoutRoleModules -HomeFiles @{ '.config\fixture\place.txt' = "a`n" }
    Assert-Success (Invoke-Vitra -Root $root -Arguments @('switch', '-Yes'))
    $inner = Join-Path $root 'home\.config\fixture\place.txt\inner.txt'
    Set-TestFile $inner "mine`n"
    Remove-Item -LiteralPath (Join-Path $root 'machine\files\.config\fixture\place.txt')

    $result = Invoke-Vitra -Root $root -Arguments @('switch', '-Yes')
    Assert-Success $result
    Assert-True (Test-Path -LiteralPath $inner) 'The withdrawal deleted a directory.'
    Assert-Match $result.Output 'place\.txt \(withdrawn, but it is no file now; it stays\)'
}

Test 'a withdrawal checks a file again directly before the delete' {
    $root = New-TestMachine -WithoutRoleModules -HomeFiles @{ '.config\fixture\race.txt' = "a`n" }
    Assert-Success (Invoke-Vitra -Root $root -Arguments @('switch', '-Yes'))
    $race = Join-Path $root 'home\.config\fixture\race.txt'
    Set-TestFile $race "a`n"
    Remove-Item -LiteralPath (Join-Path $root 'machine\files\.config\fixture\race.txt')
    Assert-Match (Invoke-Vitra -Root $root -Arguments @('plan')).Output '(?m)^~ home file ~/\.config/fixture/race\.txt \(withdrawn; Vitra deletes it\)'

    # The file changes during the package stage, after the plan of the switch.
    $edit = Join-Path $root 'edit.cmd'
    Set-TestFile $edit "@echo mine>>`"$race`"`r`n"
    $result = Invoke-Vitra -Root $root -Arguments @('switch', '-Yes') -Environment @{ VITRA_FAKE_WINGET_RUN = $edit }
    Assert-Success $result
    Assert-Match $result.Log 'winget configure'
    Assert-True ((Test-Path -LiteralPath $race) -and (Read-TestText $race) -match 'mine') 'The withdrawal deleted a file that changed after its plan.'
    Assert-Match $result.Output "(?m)^Kept [^\r\n]*race\.txt[^\r\n]*it was edited on this host"
}

Test 'switch removes a withdrawn Development link and keeps the worktree' {
    $root = New-TestRoot
    $worktree = New-TestWorktree $root
    $machine = Join-Path $root 'machine\machine.psd1'
    Set-TestFile $machine "@{ SchemaVersion = 1; Development = @{ Neovim = '$worktree' }; Modules = @{ PSReadLine = `$false } }"
    Assert-Success (Invoke-Vitra -Root $root -Arguments @('switch', '-Yes'))
    $link = Join-Path $root 'home\.config\nvim'
    Assert-True (Test-Path -LiteralPath (Join-Path $link 'init.lua')) 'The fixture has no link.'

    Set-TestFile $machine "@{ SchemaVersion = 1; Modules = @{ PSReadLine = `$false } }"
    $plan = Invoke-Vitra -Root $root -Arguments @('plan')
    Assert-Success $plan
    Assert-Match $plan.Output '(?m)^~ link Neovim: .*\(withdrawn; Vitra removes the link and keeps its target\)'
    Assert-True (Test-Path -LiteralPath $link) 'Plan removed the link.'

    $result = Invoke-Vitra -Root $root -Arguments @('switch', '-Yes')
    Assert-Success $result
    Assert-True (-not (Test-Path -LiteralPath $link)) 'Switch kept the withdrawn link.'
    Assert-True ((Test-Path -LiteralPath (Join-Path $worktree 'init.lua')) -and (Test-Path -LiteralPath (Join-Path $worktree '.git'))) 'Switch deleted a part of the worktree.'

    # A link that the operator points elsewhere is no link of Vitra.
    $elsewhere = Join-Path $root 'elsewhere'
    New-Item -ItemType Directory -Path $elsewhere | Out-Null
    Set-TestFile $machine "@{ SchemaVersion = 1; Development = @{ Neovim = '$worktree' }; Modules = @{ PSReadLine = `$false } }"
    Assert-Success (Invoke-Vitra -Root $root -Arguments @('switch', '-Yes'))
    [IO.Directory]::Delete($link, $false)
    New-Item -ItemType Junction -Path $link -Target $elsewhere | Out-Null
    Set-TestFile $machine "@{ SchemaVersion = 1; Modules = @{ PSReadLine = `$false } }"
    Assert-Failure (Invoke-Vitra -Root $root -Arguments @('switch', '-Yes')) 'is a link to'
    Assert-True (Test-Path -LiteralPath $link) 'Switch removed a link that the operator changed.'
}
