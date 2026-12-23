# Core tools, shell and development tools: Git, the home file engine,
# PowerShell 7, Neovim with its tool chain, and Herdr with separate services
# for each Git worktree.
@{
    Packages    = @{
        'Git.Git'                     = $true
        'twpayne.chezmoi'             = $true
        'Microsoft.PowerShell'        = $true
        'GitHub.cli'                  = $true
        'Neovim.Neovim'               = $true
        'tree-sitter.tree-sitter-cli' = $true
        'DEVCOM.Lua'                  = $true
        'OpenJS.NodeJS.LTS'           = $true
        'Casey.Just'                  = $true
        'Starship.Starship'           = $true
        'BurntSushi.ripgrep.MSVC'     = $true
        'sharkdp.fd'                  = $true
        'junegunn.fzf'                = $true
        'Herdr.Herdr'                 = $true
        # herdr-compose is a Python program.
        'Python.Python.3.14'          = $true
    }
    Sources     = @{
        Neovim       = $true
        HerdrCompose = $true
    }
    Tools       = @{
        ProcessCompose = $true
    }
    Modules     = @{
        PSReadLine = $true
    }
    Checkhealth = @{
        Commands = @{ nvim = $true; node = $true; pwsh = $true }
    }
}
