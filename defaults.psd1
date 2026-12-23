# Core defaults. Roles and machine.psd1 override them key by key.
@{
    SchemaVersion = 1
    Role          = 'workstation'

    # Home-relative config root. Switch declares it as XDG_CONFIG_HOME, which
    # Neovim and WezTerm read on Windows.
    ConfigHome    = '.config'

    # '<WinGet id>' = @{ Enable = $true; Version = '<pin>'; Hold = $true; Source = 'winget' }
    # or the shorthand '<WinGet id>' = $true / $false. Hold keeps an installed
    # package at its version during upgrade system; a missing one still installs.
    Packages      = @{}

    # Core home files by target path. '<target>' = $false withdraws one.
    Files         = @{}

    # Config directories from a pinned GitHub commit. Target is a directory
    # under ConfigHome. The archive owns that whole directory. HerdrPlugin also
    # links the directory as a Herdr plugin.
    Sources       = @{
        Neovim       = @{ Enable = $false; Repo = 'abnertu/orbit.nvim'; Target = 'nvim' }
        WezTerm      = @{ Enable = $false; Repo = 'Orbit-Lua/wezterm'; Target = 'wezterm' }
        HerdrCompose = @{ Enable = $false; Repo = 'abnertu/herdr-compose'; Target = 'herdr-compose'; HerdrPlugin = $true }
    }

    # '<Source>' = '<absolute path>' links a local worktree instead of the pin.
    Development   = @{}

    # Programs without a WinGet package: one executable at the root of a GitHub
    # release archive, placed in ~/.local/bin. lock pins the release.
    Tools         = @{
        ProcessCompose = @{
            Enable     = $false
            Repo       = 'F1bonacc1/process-compose'
            Asset      = 'process-compose_windows_amd64.zip'
            Executable = 'process-compose.exe'
        }
    }

    # PowerShell Gallery modules: '<Gallery id>' = @{ Enable = $true; AcceptLicense = $true }
    # or the shorthand '<Gallery id>' = $true / $false. lock pins each version.
    Modules       = @{
        PSReadLine = @{ Enable = $false }
    }

    # Commands that checkhealth expects in exactly one PATH directory.
    Checkhealth   = @{
        Commands = @{ git = $true; chezmoi = $true }
    }
}
