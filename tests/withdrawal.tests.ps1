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
}

Test 'a deleted home file comes back with the declaration, also after a failed run' {
    $root = New-TestMachine -WithoutRoleModules -HomeFiles @{ '.config\fixture\back.txt' = "a`n" }
    $source = Join-Path $root 'machine\files\.config\fixture\back.txt'
    Assert-Success (Invoke-Vitra -Root $root -Arguments @('switch', '-Yes'))
    Set-TestFile (Join-Path $root 'home\.config\fixture\back.txt') "a`n"
    Remove-Item -LiteralPath $source
    Assert-Success (Invoke-Vitra -Root $root -Arguments @('switch', '-Yes'))

    # chezmoi asks before it writes a file that it wrote and that is gone, so
    # Vitra names the file to it with --force until one apply succeeds.
    Set-TestFile $source "a`n"
    Assert-Failure (Invoke-Vitra -Root $root -Arguments @('switch', '-Yes') -Environment @{ VITRA_FAKE_CHEZMOI_EXIT = '1' }) 'exit code 1'
    [IO.File]::WriteAllText((Join-Path $root 'log.txt'), '')
    Assert-Match (Invoke-Vitra -Root $root -Arguments @('switch', '-Yes')).Log 'chezmoi apply --force \S*back\.txt '
    [IO.File]::WriteAllText((Join-Path $root 'log.txt'), '')
    Assert-NoMatch (Invoke-Vitra -Root $root -Arguments @('switch', '-Yes')).Log 'apply --force' 'after an apply that succeeded'
}

Test 'a file that an interrupted withdrawal deleted comes back with the declaration' {
    $root = New-TestMachine -WithoutRoleModules -HomeFiles @{ '.config\fixture\cut.txt' = "a`n" }
    Assert-Success (Invoke-Vitra -Root $root -Arguments @('switch', '-Yes'))
    # The run stopped after the delete: the intent names the file, and no list of deleted files does.
    Set-TestFile (Join-Path $root 'state\withdrawn.json') '{ "Pending": [ { "Kind": "file", "Target": ".config/fixture/cut.txt", "Hashes": [ "0" ] } ], "Deleted": [] }'
    [IO.File]::WriteAllText((Join-Path $root 'log.txt'), '')
    Assert-Match (Invoke-Vitra -Root $root -Arguments @('switch', '-Yes')).Log 'chezmoi apply --force \S*cut\.txt '
}

Test 'a withdrawal goes on after an interruption, and keeps what it cannot check' {
    $root = New-TestMachine -WithoutRoleModules -HomeFiles @{ '.config\fixture\late.txt' = "a`n" }
    Assert-Success (Invoke-Vitra -Root $root -Arguments @('switch', '-Yes'))
    $current = (ConvertFrom-Json (Read-TestText (Join-Path $root 'state\current.json'))).Id
    $late = Join-Path $root 'home\.config\fixture\late.txt'
    $left = Join-Path $root 'home\.config\left.txt'
    $other = Join-Path $root 'home\.config\other.txt'
    foreach ($path in $late, $left, $other) { Set-TestFile $path "a`n" }
    $hash = (Get-FileHash -Algorithm SHA256 -LiteralPath $left).Hash.ToLowerInvariant()
    # An interrupted run left its intent: one file as Vitra made it, and one that changed.
    Set-TestFile (Join-Path $root 'state\withdrawn.json') "{ `"Pending`": [ { `"Kind`": `"file`", `"Target`": `".config/left.txt`", `"Hashes`": [ `"$hash`" ] }, { `"Kind`": `"file`", `"Target`": `".config/other.txt`", `"Hashes`": [ `"0`" ] } ], `"Deleted`": [] }"
    Remove-Item -LiteralPath (Join-Path $root 'machine\files\.config\fixture\late.txt')
    # Without the artifact of the last switch, no hash says how Vitra made late.txt.
    Remove-Item -LiteralPath (Join-Path $root "state\builds\$current") -Recurse

    $result = Invoke-Vitra -Root $root -Arguments @('switch', '-Yes')
    Assert-Success $result
    Assert-True (-not (Test-Path -LiteralPath $left)) 'The next run did not finish the withdrawal.'
    Assert-True (Test-Path -LiteralPath $other) 'The next run deleted a file that changed.'
    Assert-True (Test-Path -LiteralPath $late) 'Switch deleted a file without the artifact that declared it.'
    Assert-Match $result.Output 'an earlier artifact cannot be read'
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
