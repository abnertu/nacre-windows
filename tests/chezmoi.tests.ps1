# The home stage with the chezmoi of scripts/tools.psd1. A fake chezmoi cannot
# prove the options that Vitra passes, or the status lines that plan reads.

# A machine without sources and tools, so that chezmoi fetches nothing, and
# with the pinned chezmoi in place of the fake one.
function New-TestChezmoiMachine {
    param([hashtable]$HomeFiles)
    $settings = "    Role = 'minimal'`n    Sources = @{ Neovim = `$false; HerdrCompose = `$false }`n    Tools = @{ ProcessCompose = `$false }"
    $root = New-TestMachine -WithoutRoleModules -Settings $settings -HomeFiles $HomeFiles
    $chezmoi = & (Join-Path $script:CoreRoot 'scripts\get-tool.ps1') chezmoi
    Remove-Item -LiteralPath (Join-Path $root 'bin\chezmoi.cmd')
    Copy-Item -LiteralPath $chezmoi -Destination (Join-Path $root 'bin\chezmoi.exe')
    return @{ Root = $root; Environment = @{ VITRA_FAKE_WINGET_EXPORT = (New-TestInstalledExport $root) } }
}

Test 'plan and switch agree with the pinned chezmoi about each home file' {
    $machine = New-TestChezmoiMachine -HomeFiles @{ '.vimrc' = "set number`n"; '.config\fixture\new.toml' = "a = 1`n" }
    $root = $machine.Root
    $vimrc = Join-Path $root 'home\.vimrc'

    $plan = Invoke-Vitra -Root $root -Arguments @('plan') -Environment $machine.Environment
    Assert-Success $plan
    Assert-Match $plan.Output '(?m)^\+ home file ~/\.vimrc\r?$'
    Assert-Match $plan.Output '(?m)^\+ home file ~/\.config/fixture/new\.toml\r?$'
    Assert-NoMatch $plan.Output 'home target' 'for the directory above a home file'
    Assert-True (-not (Test-Path -LiteralPath $vimrc)) 'Plan wrote a home file.'

    Assert-Success (Invoke-Vitra -Root $root -Arguments @('switch', '-Yes') -Environment $machine.Environment)
    Assert-True ((Read-TestText $vimrc) -ceq "set number`n") 'Switch did not write the home file.'
    $plan = Invoke-Vitra -Root $root -Arguments @('plan') -Environment $machine.Environment
    Assert-Match $plan.Output '(?m)^Plan: 0 changes, [1-9]\d* unchanged\.\r?$'

    Set-TestFile $vimrc "set number`nset ruler`n"
    $plan = Invoke-Vitra -Root $root -Arguments @('plan') -Environment $machine.Environment
    Assert-Match $plan.Output '(?m)^~ home file ~/\.vimrc \(edited on this host since the last apply\)\r?$'
    Assert-Match $plan.Output '(?m)^Plan: 1 change, '
}

Test 'a rollback brings back a home file that a switch deleted' {
    $machine = New-TestChezmoiMachine -HomeFiles @{ '.vimrc' = "set number`n"; '.config\fixture\gone.txt' = "a`n" }
    $root = $machine.Root
    $gone = Join-Path $root 'home\.config\fixture\gone.txt'
    Assert-Success (Invoke-Vitra -Root $root -Arguments @('switch', '-Yes') -Environment $machine.Environment)
    Remove-Item -LiteralPath (Join-Path $root 'machine\files\.config\fixture\gone.txt')

    $result = Invoke-Vitra -Root $root -Arguments @('switch', '-Yes') -Environment $machine.Environment
    Assert-Success $result
    Assert-Match $result.Output '(?m)^Deleted ~/\.config/fixture/gone\.txt'
    Assert-True (-not (Test-Path -LiteralPath $gone)) 'Switch kept the withdrawn file.'

    # chezmoi still knows the file. Without a terminal it would stop and ask.
    $result = Invoke-Vitra -Root $root -Arguments @('rollback', '1', '-Yes') -Environment $machine.Environment
    Assert-Success $result
    Assert-True ((Test-Path -LiteralPath $gone) -and (Read-TestText $gone) -ceq "a`n") 'The rollback did not bring the file back.'
}

Test 'switch -Yes replaces a home file that was there before, and keeps its copy' {
    $machine = New-TestChezmoiMachine -HomeFiles @{ '.vimrc' = "set number`n" }
    $root = $machine.Root
    $vimrc = Join-Path $root 'home\.vimrc'
    Set-TestFile $vimrc "mine`n"
    Assert-Success (Invoke-Vitra -Root $root -Arguments @('switch', '-Yes') -Environment $machine.Environment)
    Assert-True ((Read-TestText $vimrc) -ceq "set number`n") 'Switch did not replace the file.'
    $copies = @(Get-ChildItem -LiteralPath (Join-Path $root 'state\originals') -Recurse -File -Force)
    Assert-True ($copies.Count -eq 1 -and (Read-TestText $copies[0].FullName) -ceq "mine`n") 'The copy is not the file from before.'
}
