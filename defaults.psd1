# Core defaults. Roles and machine.psd1 override them key by key.
# The comment above each setting is its documentation: scripts/docs.ps1 copies
# it into docs/reference/settings.md, so write it in Markdown.
@{
    # The version of this format. Each `machine.psd1` must declare it.
    SchemaVersion = 1

    # The baseline of the machine: `minimal` or `workstation`. The [package
    # reference](packages.md) lists the content of each role.
    Role          = 'workstation'

    # The config root, relative to the home directory. `switch` declares it as
    # `XDG_CONFIG_HOME`, which Neovim and WezTerm read on Windows.
    ConfigHome    = '.config'

    # WinGet packages by id. `'<id>' = $true` declares a package, and `$false`
    # withdraws one of the role. The long form is a map with these fields:
    #
    # - `Enable`: whether the package is declared.
    # - `Version`: the version to install and keep.
    # - `Hold`: `$true` keeps an installed package at its version during
    #   `upgrade system`. A missing package still gets installed.
    # - `Source`: `winget`, the default, or `msstore`.
    Packages      = @{}

    # Core home files by target path. `'<target>' = $false` withdraws one, so
    # that the machine can own the target.
    Files         = @{}

    # Config directories from a pinned GitHub commit. The archive owns its
    # whole directory. Each source has these fields:
    #
    # - `Enable`: whether the source is declared. `$true` or `$false` alone is
    #   the short form.
    # - `Repo`: the GitHub repository, as `owner/name`.
    # - `Target`: the name of the directory below `ConfigHome`.
    # - `HerdrPlugin`: `$true` also links the directory as a Herdr plugin.
    Sources       = @{
        Neovim       = @{ Enable = $false; Repo = 'abnertu/orbit.nvim'; Target = 'nvim' }
        WezTerm      = @{ Enable = $false; Repo = 'Orbit-Lua/wezterm'; Target = 'wezterm' }
        HerdrCompose = @{ Enable = $false; Repo = 'abnertu/herdr-compose'; Target = 'herdr-compose'; HerdrPlugin = $true }
    }

    # Local worktrees by source name. `'<Source>' = '<absolute path>'` links the
    # worktree in place of the pinned archive.
    Development   = @{}

    # Programs without a WinGet package: one executable at the root of a GitHub
    # release archive, which `switch` puts in `~/.local/bin`. Each tool has
    # these fields:
    #
    # - `Enable`: whether the tool is declared. `$true` or `$false` alone is the
    #   short form.
    # - `Repo`: the GitHub repository, as `owner/name`.
    # - `Asset`: the file name of the release archive.
    # - `Executable`: the name of the `.exe` file in the archive.
    Tools         = @{
        ProcessCompose = @{
            Enable     = $false
            Repo       = 'F1bonacc1/process-compose'
            Asset      = 'process-compose_windows_amd64.zip'
            Executable = 'process-compose.exe'
        }
    }

    # PowerShell Gallery modules by id. `$true` or `$false` alone is the short
    # form of `Enable`. `AcceptLicense = $true` accepts the license of a module
    # that requires it.
    Modules       = @{
        PSReadLine = @{ Enable = $false }
    }

    # `Commands` names the programs that `checkhealth` expects in exactly one
    # PATH directory. `'<command>' = $false` withdraws one.
    Checkhealth   = @{
        Commands = @{ git = $true; chezmoi = $true }
    }
}
