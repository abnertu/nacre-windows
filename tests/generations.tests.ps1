# generations, rollback, changes and uninstall.

# Switch a machine to each content of ~/.vimrc in turn. Returns the artifacts.
function Invoke-TestGenerations {
    param([string]$Root, [string[]]$Contents)

    foreach ($content in $Contents) {
        Set-TestFile (Join-Path $Root 'machine\files\.vimrc') "$content`n"
        Assert-Success (Invoke-Vitra -Root $Root -Arguments @('switch', '-Yes'))
        (ConvertFrom-Json (Read-TestText (Join-Path $Root 'state\current.json'))).Id
    }
}

function Get-TestGenerationMarks {
    param([string]$Root)
    $result = Invoke-Vitra -Root $Root -Arguments @('generations')
    Assert-Success $result
    return (@([regex]::Matches($result.Output, '(?m)^([* ]) +(\d+)  \d{4}-\d\d-\d\d \d\d:\d\d  \S+') | ForEach-Object { $_.Groups[1].Value + $_.Groups[2].Value }) -join ',')
}

Test 'generations lists each completed switch to another artifact' {
    $root = New-TestMachine -WithoutRoleModules
    Assert-Match (Invoke-Vitra -Root $root -Arguments @('generations')).Output 'no completed switch'
    $ids = Invoke-TestGenerations -Root $root -Contents 'a', 'a', 'b', 'a'
    Assert-True ((Get-TestGenerationMarks $root) -ceq ' 1, 2,*3') "The list is '$(Get-TestGenerationMarks $root)'."
    Assert-True ($ids[0] -eq $ids[3] -and $ids[0] -ne $ids[2]) 'The fixture has wrong artifacts.'

    Set-TestFile (Join-Path $root 'machine\files\.vimrc') "c`n"
    foreach ($code in '-2147467259', '-1978286069') { Invoke-Vitra -Root $root -Arguments @('switch') -Environment @{ VITRA_FAKE_WINGET_EXIT = $code } | Out-Null }
    Assert-True ((Get-TestGenerationMarks $root) -ceq ' 1, 2,*3') 'A failed or declined switch is a generation.'
}

Test 'generations counts the switch of a core without generations' {
    $root = New-TestMachine -WithoutRoleModules
    $first = Invoke-TestGenerations -Root $root -Contents 'a'
    Remove-Item -LiteralPath (Join-Path $root 'state\generations') -Recurse
    Assert-True ((Get-TestGenerationMarks $root) -ceq '*1') 'The switch of current.json is not generation 1.'
    Invoke-TestGenerations -Root $root -Contents 'b' | Out-Null
    Assert-True ((Get-TestGenerationMarks $root) -ceq ' 1,*2') 'The next switch is not generation 2.'
    Assert-Match (Read-TestText (Join-Path $root 'state\generations\1.json')) $first

    # Such a core also switches after the first record.
    $current = Join-Path $root 'state\current.json'
    $text = Read-TestText $current
    $older = $text -replace '"Id": "[0-9a-f]+"', "`"Id`": `"$first`""
    Set-TestFile $current ($older -replace '"Switched": "\d{4}', '"Switched": "2001')
    Assert-True ((Get-TestGenerationMarks $root) -ceq ' 1,*2') 'An old current.json is a generation.'
    Set-TestFile $current ($text -replace '"Switched": "\d{4}', '"Switched": "2999')
    Assert-True ((Get-TestGenerationMarks $root) -ceq ' 1,*2') 'A later switch of the same artifact is a generation.'
    Set-TestFile $current ($older -replace '"Switched": "\d{4}', '"Switched": "2999')
    Assert-True ((Get-TestGenerationMarks $root) -ceq ' 1, 2,*3') 'A later switch of such a core is not a generation.'
}

Test 'generations skips a record that a crash left incomplete' {
    $root = New-TestMachine -WithoutRoleModules
    Invoke-TestGenerations -Root $root -Contents 'a', 'b' | Out-Null

    foreach ($content in '', '{ "Id": "x" }') {
        Set-TestFile (Join-Path $root 'state\generations\3.json') $content
        Set-TestFile (Join-Path $root 'state\current.json') $content
        Assert-Match (Invoke-Vitra -Root $root -Arguments @('generations')).Output 'Skipped the unreadable record'
        Assert-True ((Get-TestGenerationMarks $root) -ceq ' 1,*2') 'An incomplete record is a generation.'
        Assert-Success (Invoke-Vitra -Root $root -Arguments @('status'))
    }

    # A second name of each file keeps the old text only when a write replaces
    # the file in one step. A crash during a write in place would leave a part.
    $records = @{ 'generation' = 'state\generations\3.json'; 'current' = 'state\current.json' }
    foreach ($name in $records.Keys) { New-Item -ItemType HardLink -Path (Join-Path $root "$name.old") -Target (Join-Path $root $records[$name]) | Out-Null }
    Invoke-TestGenerations -Root $root -Contents 'c' | Out-Null
    Assert-True ((Get-TestGenerationMarks $root) -ceq ' 1, 2,*3') 'The next switch did not replace the empty record.'
    foreach ($name in $records.Keys) { Assert-True ((Read-TestText (Join-Path $root "$name.old")) -ceq $content) "The $name record was written in place." }
}

Test 'rollback applies an earlier artifact as the newest generation' {
    $root = New-TestMachine -WithoutRoleModules -Settings "    Packages = @{ 'Fixture.Missing' = `$true }"
    $ids = Invoke-TestGenerations -Root $root -Contents 'a', 'b'
    Set-TestFile (Join-Path $root 'state\generations\1.json') "{ `"Id`": `"$($ids[0])`", `"Revision`": `"0123456789ab`", `"Switched`": `"2026-01-02T03:04:05.0000000Z`" }"
    # Generation 3 has one file that generation 1 does not declare.
    Set-TestFile (Join-Path $root 'machine\files\.config\extra.txt') "x`n"
    Invoke-TestGenerations -Root $root -Contents 'b' | Out-Null
    [IO.File]::WriteAllText((Join-Path $root 'log.txt'), '')
    # The fake chezmoi writes no file, so the test writes what generation 3 applied.
    $extra = Join-Path $root 'home\.config\extra.txt'
    Set-TestFile $extra "x`n"

    $result = Invoke-Vitra -Root $root -Arguments @('rollback', '1') -Environment @{ VITRA_FAKE_WINGET_EXPORT = (New-TestInstalledExport -Root $root -Without 'Fixture.Missing') }
    Assert-Success $result
    Assert-Match $result.Log "chezmoi apply --source \S*$($ids[0])\\home .*--interactive"
    Assert-True ((Get-TestConfiguredIds $root) -eq 'Fixture.Missing') 'Rollback did not install the missing package alone.'
    Assert-Match $result.Output '(?m)^Deleted ~/\.config/extra\.txt'
    Assert-True (-not (Test-Path -LiteralPath $extra)) 'The rollback kept a file that generation 1 does not declare.'
    Assert-NoMatch $result.Output '(Deleted|Kept)[^\n]*\.vimrc'
    Assert-True ((Get-TestGenerationMarks $root) -ceq ' 1, 2, 3,*4') 'Rollback did not add a generation.'
    Assert-Match (Invoke-Vitra -Root $root -Arguments @('status')).Output 'from 0123456789ab, generation 4'
    Assert-Failure (Invoke-Vitra -Root $root -Arguments @('checkhealth')) 'configuration changed since the last switch'

    # Without a number, the generation before the newest: here generation 3.
    $result = Invoke-Vitra -Root $root -Arguments @('rollback', '-Yes')
    Assert-Success $result
    Assert-Match $result.Output 'Roll back to generation 3 '
    Assert-NoMatch (@($result.Log -split "`n" | Where-Object { $_ -match 'chezmoi apply' })[-1]) '--interactive'

    # An earlier generation with the newest artifact: the record of the newest.
    # The artifact of generation 5 is the one of generation 3.
    $result = Invoke-Vitra -Root $root -Arguments @('rollback', '3', '-Yes')
    Assert-Success $result
    Assert-Match $result.Output 'Roll back to generation 5 '
    Assert-True ((Get-TestGenerationMarks $root) -ceq ' 1, 2, 3, 4,*5') 'The newest artifact added a generation.'

    # A failed switch leaves files that the newest generation does not declare.
    Set-TestFile (Join-Path $root 'machine\files\.config\failed.txt') 'x'
    Assert-Failure (Invoke-Vitra -Root $root -Arguments @('switch', '-Yes') -Environment @{ VITRA_FAKE_CHEZMOI_EXIT = '1' }) 'exit code 1'
    Remove-Item -LiteralPath (Join-Path $root 'machine\files\.config\failed.txt')
    Set-TestFile (Join-Path $root 'home\.config\failed.txt') 'x'
    $result = Invoke-Vitra -Root $root -Arguments @('rollback', '5', '-Yes')
    Assert-Success $result
    Assert-Match $result.Output '(?m)^Deleted ~/\.config/failed\.txt'

    # The replaced artifact is gone.
    Remove-Item -LiteralPath (Join-Path $root "state\builds\$((ConvertFrom-Json (Read-TestText (Join-Path $root 'state\current.json'))).Id)") -Recurse
    $result = Invoke-Vitra -Root $root -Arguments @('rollback', '-Yes')
    Assert-Success $result
    Assert-Match $result.Output 'an earlier artifact cannot be read'
    Invoke-TestGenerations -Root $root -Contents 'b' | Out-Null
    Assert-True ((Get-TestGenerationMarks $root) -ceq ' 1, 2, 3, 4, 5, 6,*7') 'A switch did not return to the declaration.'
}

Test 'a second run waits for a running switch' {
    $root = New-TestMachine -WithoutRoleModules
    Invoke-TestGenerations -Root $root -Contents 'a' | Out-Null
    $hold = Join-Path $root 'hold'

    $cases = @(
        @{ Arguments = @('switch', '-Yes'); Marks = ' 1, 2,*3' }
        # The running switch adds generation 4, so the target is 3 and not 2.
        @{ Arguments = @('rollback', '-Yes'); Output = 'Roll back to generation 3 '; Marks = ' 1, 2, 3, 4,*5' }
        @{ Arguments = @('uninstall', '-Yes'); Marks = '' }
    )

    foreach ($case in $cases) {
        $runs = @()
        Set-TestFile $hold ''
        [IO.File]::WriteAllText((Join-Path $root 'log.txt'), '')

        try {
            Set-TestFile (Join-Path $root 'machine\files\.vimrc') "first $($case.Arguments[0])`n"
            $runs += Start-Vitra -Root $root -Name 'first' -Arguments @('switch', '-Yes')
            Wait-TestText (Join-Path $root 'log.txt') 'chezmoi apply'
            Set-TestFile (Join-Path $root 'machine\files\.vimrc') "second $($case.Arguments[0])`n"
            $runs += Start-Vitra -Root $root -Name 'second' -Arguments $case.Arguments
            Wait-TestText (Join-Path $root 'second.txt') 'Another Vitra run'
            Assert-True (Test-Path (Join-Path $root 'state\pending.json')) 'The first run was over before the second started.'
        } finally {
            Remove-Item -LiteralPath $hold
            Wait-Vitra $runs
        }

        foreach ($run in $runs) { Assert-True ($run.ExitCode -eq 0) "$($case.Arguments[0]): $(Read-TestText (Join-Path $root 'first.txt')) $(Read-TestText (Join-Path $root 'second.txt'))" }
        if ($case['Output']) { Assert-Match (Read-TestText (Join-Path $root 'second.txt')) $case.Output }
        if ($case.Marks) { Assert-True ((Get-TestGenerationMarks $root) -ceq $case.Marks) "After $($case.Arguments[0]), the list is '$(Get-TestGenerationMarks $root)'." }
    }

    Assert-True (-not (Test-Path (Join-Path $root 'state\builds'))) 'Uninstall did not delete the state after the switch.'
}

Test 'rollback refuses a wrong number and a changed artifact and changes nothing' {
    $root = New-TestMachine -WithoutRoleModules
    Assert-Failure (Invoke-Vitra -Root $root -Arguments @('rollback')) 'no earlier generation'
    $ids = Invoke-TestGenerations -Root $root -Contents 'a', 'b'
    $current = Read-TestText (Join-Path $root 'state\current.json')
    [IO.File]::WriteAllText((Join-Path $root 'log.txt'), '')
    $artifact = Join-Path $root "state\builds\$($ids[0])"
    $receipt = Join-Path $artifact 'receipt.json'
    $text = Read-TestText $receipt

    $cases = @(
        @{ Arguments = @('7'); Error = 'no generation 7' }
        @{ Arguments = @('0'); Error = 'Usage: rollback' }
        @{ Arguments = @('x'); Error = 'Usage: rollback' }
        @{ Arguments = @('1', '2'); Error = 'Usage: rollback' }
        @{ Change = { Set-TestFile (Join-Path $artifact 'home\run_x.cmd') 'x' }; Undo = { Remove-Item (Join-Path $artifact 'home\run_x.cmd') }; Error = 'changed: home/run_x\.cmd' }
        @{ Change = { Set-TestFile (Join-Path $artifact 'home\dot_vimrc') 'x' }; Undo = { Set-TestFile (Join-Path $artifact 'home\dot_vimrc') "a`n" }; Error = 'changed: home/dot_vimrc' }
        @{ Change = { Remove-Item (Join-Path $artifact 'home\dot_vimrc') }; Undo = { Set-TestFile (Join-Path $artifact 'home\dot_vimrc') "a`n" }; Error = 'home/dot_vimrc is missing' }
        @{ Change = { Set-TestFile $receipt $text.Replace('"Owner": "machine"', '"Owner": "other"') }; Undo = { Set-TestFile $receipt $text }; Error = 'changed: receipt\.json' }
        @{ Change = { Set-TestFile $receipt ($text -replace '("SchemaVersion": )\d+', '${1}99') }; Undo = { Set-TestFile $receipt $text }; Error = 'schema version 99' }
        @{ Change = { Remove-Item $artifact -Recurse }; Undo = { }; Error = 'does not exist' }
    )

    foreach ($case in $cases) {
        $arguments = @('rollback', '-Yes')
        if ($case['Arguments']) { $arguments = @('rollback') + $case.Arguments }
        if ($case['Change']) { & $case.Change }
        Assert-Failure (Invoke-Vitra -Root $root -Arguments $arguments) $case.Error
        if ($case['Undo']) { & $case.Undo }
    }

    Assert-NoMatch (Read-TestText (Join-Path $root 'log.txt')) 'configure|apply'
    Assert-True (-not (Test-Path (Join-Path $root 'state\pending.json'))) 'A refused rollback left the pending marker.'
    Assert-True ((Read-TestText (Join-Path $root 'state\current.json')) -ceq $current) 'A refused rollback changed current.json.'
}

Test 'changes shows what a package stage changed' {
    $root = New-TestMachine -WithoutRoleModules -Settings "    Packages = @{ 'Fixture.New' = `$true; 'Fixture.Old' = `$true; 'Fixture.Odd' = `$true; 'Fixture.Blind' = `$true; 'Fixture.Late' = `$true; 'Fixture.Broken' = `$true }"
    $result = Invoke-Vitra -Root $root -Arguments @('changes')
    Assert-Success $result
    Assert-Match $result.Output 'No recorded package change'

    $after = Join-Path $root 'after.json'
    # A declined agreement gives no record.
    $kept = New-TestInstalledExport -Root $root -Without 'Fixture.New'
    Copy-Item $kept (Join-Path $root 'declined.json')
    Copy-Item (New-TestInstalledExport -Root $root) (Join-Path $root 'all.json')
    Invoke-Vitra -Root $root -Arguments @('switch') -Environment @{ VITRA_FAKE_WINGET_EXPORT = (Join-Path $root 'declined.json'); VITRA_FAKE_WINGET_EXPORT_AFTER = (Join-Path $root 'all.json'); VITRA_FAKE_WINGET_EXIT = '-1978286069' } | Out-Null
    Assert-Match (Invoke-Vitra -Root $root -Arguments @('changes')).Output 'No recorded package change'
    Remove-Item (Join-Path $root 'log.txt.configure')

    # Export never matches Fixture.Late, which is installed after the run, and it
    # never knows the version of Fixture.Blind.
    Move-Item (New-TestInstalledExport -Root $root -Without 'Fixture.Late', 'Fixture.Broken' -Versions @{ 'Fixture.New' = '3.0'; 'Fixture.Old' = '1.1'; 'Fixture.Odd' = '5.0'; 'Fixture.Blind' = '' }) $after
    $before = New-TestInstalledExport -Root $root -Without 'Fixture.New', 'Fixture.Odd', 'Fixture.Late', 'Fixture.Broken' -Versions @{ 'Fixture.Blind' = '' }
    # Export does not match Fixture.Odd, but winget list does. WinGet cannot tell
    # after the run whether Fixture.Broken is installed.
    $environment = @{ VITRA_FAKE_WINGET_EXPORT = $before; VITRA_FAKE_WINGET_EXPORT_AFTER = $after; VITRA_FAKE_WINGET_INSTALLED = 'Fixture.Odd'; VITRA_FAKE_WINGET_INSTALLED_AFTER = 'Fixture.Odd;Fixture.Late'; VITRA_FAKE_WINGET_BROKEN_AFTER = 'Fixture.Broken'; VITRA_FAKE_WINGET_UPGRADES = (New-TestUpgradeTable -Root $root -Ids @('Fixture.Old', 'Fixture.Odd')); VITRA_FAKE_WINGET_EXIT = '-2147467259' }
    $result = Invoke-Vitra -Root $root -Arguments @('upgrade', 'system', '-Yes') -Environment $environment
    Assert-Failure $result '0x80004005'
    Assert-Match $result.Output 'will not show Fixture\.Broken'

    $expected = '(?m)^\d{4}-\d\d-\d\d \d\d:\d\d\r?\n\+ Fixture\.Late unknown\r?\n\+ Fixture\.New 3\.0\r?\n~ Fixture\.Odd unknown -> 5\.0\r?\n~ Fixture\.Old 1\.0 -> 1\.1\r?\n(?!.*[+~-] )'
    Assert-Match (Invoke-Vitra -Root $root -Arguments @('changes')).Output $expected

    # An earlier run, and a later run that changed nothing.
    Set-TestFile (Join-Path $root 'state\changes\20260102T030405000.json') '{ "Started": "2026-01-02T12:00:00.0000000Z", "Packages": [{ "Id": "Fixture.Gone", "Old": "1.0", "New": "" }] }'
    Assert-Success (Invoke-Vitra -Root $root -Arguments @('switch') -Environment @{ VITRA_FAKE_WINGET_EXPORT = $before })
    Assert-True (@(Get-ChildItem (Join-Path $root 'state\changes')).Count -eq 2) 'A run without a change has a record.'
    Assert-Match (Invoke-Vitra -Root $root -Arguments @('changes')).Output $expected
    Assert-Match (Invoke-Vitra -Root $root -Arguments @('changes', '2026-01-01', '10:00')).Output '(?s)- Fixture\.Gone 1\.0.*\+ Fixture\.New 3\.0'
    Assert-NoMatch (Invoke-Vitra -Root $root -Arguments @('changes', '2026-01-04')).Output 'Fixture\.Gone'
    Assert-Failure (Invoke-Vitra -Root $root -Arguments @('changes', 'yesterdayish')) 'is no time'

    # Without a record, the switch still completes: a file is in its place.
    Remove-Item (Join-Path $root 'state\changes') -Recurse
    Set-TestFile (Join-Path $root 'state\changes') 'x'
    $before = New-TestInstalledExport -Root $root -Without 'Fixture.New'
    $result = Invoke-Vitra -Root $root -Arguments @('switch', '-Yes') -Environment @{ VITRA_FAKE_WINGET_EXPORT = $before; VITRA_FAKE_WINGET_EXPORT_AFTER = $after }
    Assert-Success $result
    Assert-Match $result.Output 'will not show this run'
}

Test 'uninstall deletes the state alone, also from the cached core' {
    $root = New-TestMachine -WithoutRoleModules
    Assert-Match (Invoke-Vitra -Root $root -Arguments @('uninstall')).Output 'manages nothing'
    Invoke-TestGenerations -Root $root -Contents 'a' | Out-Null
    Set-TestFile (Join-Path $root 'state\pending.json') '{ "Id": "x", "Started": "2026-01-02T03:04:05.0000000Z" }'
    Set-TestFile (Join-Path $root 'state\own.txt') 'x'
    Set-TestFile (Join-Path $root 'home\.vimrc') 'x'
    # It must also work with a declaration that no longer evaluates.
    Set-TestFile (Join-Path $root 'machine\machine.psd1') '@{ Nope = 1 }'
    $core = Join-Path $root ('state\core\' + 'a' * 40)
    New-Item -ItemType Directory -Path $core | Out-Null
    foreach ($item in 'lib', 'vitra-core.ps1', 'VERSION') { Copy-Item -LiteralPath (Join-Path $script:CoreRoot $item) -Destination $core -Recurse }
    $run = { param([string[]]$Arguments) Invoke-TestScript -Root $root -Script (Join-Path $core 'vitra-core.ps1') -Arguments ($Arguments + @('-Machine', (Join-Path $root 'machine'))) }

    $preview = & $run @('uninstall')
    Assert-Success $preview
    Assert-Match $preview.Output 'Nothing changed'
    Assert-Match $preview.Output 'XDG_CONFIG_HOME'
    Assert-True (Test-Path (Join-Path $root 'state\current.json')) 'The preview deleted the state.'

    Assert-Success (& $run @('uninstall', '-Yes'))
    Assert-True ((@(Get-ChildItem (Join-Path $root 'state') -Name) -join ' ') -eq 'own.txt') "The state directory holds '$(Get-ChildItem (Join-Path $root 'state') -Name)'."
    Remove-Item (Join-Path $root 'state\own.txt')
    Copy-Item -LiteralPath (Join-Path $script:CoreRoot 'VERSION') -Destination (New-Item -ItemType Directory -Path $core)
    $result = Invoke-Vitra -Root $root -Arguments @('uninstall', '-Yes')
    Assert-Match $result.Output 'manages nothing'
    Assert-True (-not (Test-Path (Join-Path $root 'state'))) 'The empty state directory stayed.'
    Assert-True (Test-Path (Join-Path $root 'home\.vimrc')) 'Uninstall deleted a home file.'

    Set-TestFile (Join-Path $root 'machine\machine.psd1') "@{ SchemaVersion = 1; Modules = @{ PSReadLine = `$false } }"
    Assert-Success (Invoke-Vitra -Root $root -Arguments @('switch', '-Yes'))
}
