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
