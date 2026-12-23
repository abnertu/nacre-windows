# The shell, command-line and development tools of nacre's base and dev
# profiles, Neovim with its tool chain, and Herdr with separate services for
# each Git worktree. No package of this role installs a service.
@{
    # The comment of each package names the package of nacre, or says why only
    # Windows has it. scripts/docs.ps1 copies it into docs/reference/packages.md.
    Packages    = @{
        'Git.Git'                     = $true # git
        'twpayne.chezmoi'             = $true # Replaces Home Manager, which does not run on Windows.
        'Microsoft.PowerShell'        = $true # Replaces zsh, which does not run on Windows.
        'Starship.Starship'           = $true # Replaces Powerlevel10k, which supports only zsh.
        'GitHub.cli'                  = $true # gh
        'Casey.Just'                  = $true # just
        'sharkdp.bat'                 = $true # bat
        'aristocratos.btop4win'       = $true # btop
        'hpjansson.Chafa'             = $true # chafa
        'Fastfetch-cli.Fastfetch'     = $true # fastfetch
        'sharkdp.fd'                  = $true # fd
        'junegunn.fzf'                = $true # fzf
        'charmbracelet.gum'           = $true # gum
        'jqlang.jq'                   = $true # jq
        'lsd-rs.lsd'                  = $true # lsd
        '7zip.7zip'                   = $true # p7zip
        'BurntSushi.ripgrep.MSVC'     = $true # ripgrep
        'tldr-pages.tlrc'             = $true # tldr
        'JernejSimoncic.Wget'         = $true # wget
        'yt-dlp.yt-dlp'               = $true # yt-dlp
        'Neovim.Neovim'               = $true # neovim
        'tree-sitter.tree-sitter-cli' = $true # tree-sitter
        'DEVCOM.Lua'                  = $true # lua
        'JesseDuffield.lazygit'       = $true # lazygit
        'OpenJS.NodeJS.LTS'           = $true # nodejs
        'pnpm.pnpm'                   = $true # pnpm
        'Herdr.Herdr'                 = $true # herdr
        'Python.Python.3.14'          = $true # python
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
