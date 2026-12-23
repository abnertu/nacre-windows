# Setting reference

Generated from `defaults.psd1` and its comments by `scripts/docs.ps1`. Do not edit it.
Set these settings in the `machine.psd1` of the machine. An unset setting keeps the default or the value of the role.

## `SchemaVersion`

Type: `int`. Default: `1`.

The version of this format. Each `machine.psd1` must declare it.

## `Role`

Type: `string`. Default: `'workstation'`.

The baseline of the machine: `minimal` or `workstation`. The [package
reference](packages.md) lists the content of each role.

## `ConfigHome`

Type: `string`. Default: `'.config'`.

The config root, relative to the home directory. `switch` declares it as
`XDG_CONFIG_HOME`, which Neovim and WezTerm read on Windows.

## `Packages`

Type: `map of { Enable: bool; Hold: bool; Source: string; Version: string }`. Default: `@{}`.

WinGet packages by id. `'<id>' = $true` declares a package, and `$false`
withdraws one of the role. The long form is a map with these fields:

- `Enable`: whether the package is declared.
- `Version`: the version to install and keep.
- `Hold`: `$true` keeps an installed package at its version during
  `upgrade system`. A missing package still gets installed.
- `Source`: `winget`, the default, or `msstore`.

## `Files`

Type: `map of bool`. Default: `@{}`.

Core home files by target path. `'<target>' = $false` withdraws one, so
that the machine can own the target.

## `Sources`

Type: `map of { Enable: bool; HerdrPlugin: bool; Repo: string; Target: string }`.

Config directories from a pinned GitHub commit. The archive owns its
whole directory. Each source has these fields:

- `Enable`: whether the source is declared. `$true` or `$false` alone is
  the short form.
- `Repo`: the GitHub repository, as `owner/name`.
- `Target`: the name of the directory below `ConfigHome`.
- `HerdrPlugin`: `$true` also links the directory as a Herdr plugin.

Default:

```powershell
Sources       = @{
    Neovim       = @{ Enable = $false; Repo = 'abnertu/orbit.nvim'; Target = 'nvim' }
    WezTerm      = @{ Enable = $false; Repo = 'Orbit-Lua/wezterm'; Target = 'wezterm' }
    HerdrCompose = @{ Enable = $false; Repo = 'abnertu/herdr-compose'; Target = 'herdr-compose'; HerdrPlugin = $true }
}
```

## `Development`

Type: `map of string`. Default: `@{}`.

Local worktrees by source name. `'<Source>' = '<absolute path>'` links the
worktree in place of the pinned archive.

## `Tools`

Type: `map of { Asset: string; Enable: bool; Executable: string; Repo: string }`.

Programs without a WinGet package: one executable at the root of a GitHub
release archive, which `switch` puts in `~/.local/bin`. Each tool has
these fields:

- `Enable`: whether the tool is declared. `$true` or `$false` alone is the
  short form.
- `Repo`: the GitHub repository, as `owner/name`.
- `Asset`: the file name of the release archive.
- `Executable`: the name of the `.exe` file in the archive.

Default:

```powershell
Tools         = @{
    ProcessCompose = @{
        Enable     = $false
        Repo       = 'F1bonacc1/process-compose'
        Asset      = 'process-compose_windows_amd64.zip'
        Executable = 'process-compose.exe'
    }
}
```

## `Modules`

Type: `map of { AcceptLicense: bool; Enable: bool }`.

PowerShell Gallery modules by id. `$true` or `$false` alone is the short
form of `Enable`. `AcceptLicense = $true` accepts the license of a module
that requires it.

Default:

```powershell
Modules       = @{
    PSReadLine = @{ Enable = $false }
}
```

## `Checkhealth`

Type: `{ Commands: map of bool }`.

`Commands` names the programs that `checkhealth` expects in exactly one
PATH directory. `'<command>' = $false` withdraws one.

Default:

```powershell
Checkhealth   = @{
    Commands = @{ git = $true; chezmoi = $true }
}
```
