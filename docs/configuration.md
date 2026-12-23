# Configuration

A machine repository declares only what differs from the defaults.

Precedence, from low to high: `defaults.psd1`, the role chain in `roles/`, then `machine.psd1`.
A later layer replaces a value and merges a map key by key.
Load order does not set precedence.

| Setting | Default | Meaning |
| --- | --- | --- |
| `SchemaVersion` | required | Must be `1`. |
| `Role` | `workstation` | `minimal` has the core, shell and development tools. `workstation` adds WezTerm. |
| `ConfigHome` | `.config` | Home-relative config root. `switch` declares it as `XDG_CONFIG_HOME`. |
| `Packages` | from the role | `'<WinGet id>' = $true`, `$false`, or `@{ Enable; Version; Hold; Source }`. `Hold` keeps an installed version during `upgrade system`. |
| `Files` | all core files | `'<target>' = $false` withdraws a core home file. |
| `Sources` | from the role | Pinned config directories: `@{ Enable; Repo; Target; HerdrPlugin }`. |
| `Tools` | from the role | Pinned programs from GitHub releases: `@{ Enable; Repo; Asset; Executable }`. |
| `Development` | none | `'<Source>' = '<absolute path>'` links a local worktree instead of the pin. |
| `Modules` | from the role | PowerShell Gallery modules: `'<Gallery id>' = $true`, `$false`, or `@{ Enable; AcceptLicense }`. |
| `Checkhealth.Commands` | from the role | Commands that must be in exactly one PATH directory. |

`machine.psd1` holds constants only. nacre-windows rejects an unknown setting and a value of the wrong type.
[The machine template](../templates/machine/machine.psd1) shows each setting.

## Home files

The core owns `files/home/`. The machine owns its own `files/`.
Both hold each file under its target name, such as `files/.config/starship.toml` for `~/.config/starship.toml`.
Build gives each file its chezmoi source name.

- Each target has one owner. To replace a core file, withdraw it in `Files` and add your file.
- Declare static files only. A name that looks like a chezmoi attribute, such as `run_x` or `x.tmpl`, stays a literal file name.
- nacre-windows rejects links and `.chezmoi*` files.
- A machine `home/` directory is an error. Move its files to `files/` under their target names.
- A home file cannot be inside a source directory.
- Put personal PowerShell code in `.config/powershell/profile.d/*.ps1`. The core profile loads it.

Add this line to `$PROFILE.CurrentUserCurrentHost` of each PowerShell host:

```powershell
. (Join-Path $HOME '.config/powershell/profile.ps1')
```

The core profile defines a `nacre` function. It runs the machine's `nacre.ps1` from any directory.
It finds the checkout in `NACRE_DIR`, else `~/.config/nacre`.
The machine is that checkout or its `windows/` subdirectory, whichever holds `machine.psd1`.

## Sources

A source is a config directory from one GitHub commit.
The `minimal` role enables Neovim and HerdrCompose, and the `workstation` role adds WezTerm.

- `sources.lock.json` pins the core defaults. `nacre-windows.lock.json` in the machine repository wins over them.
- The source name `core` is reserved. Rename any source that uses it, including its lock and Development entries.
- A source with another `Repo` needs a machine pin: run `.\nacre.ps1 lock <Source>`.

The archive owns its whole directory. chezmoi removes other files there, such as a `.git` directory.

To develop a source, set its `Development` path to a local worktree.
`switch` then makes a junction from the target to the worktree.

`switch` stops in these cases:

- A target is a link but the source uses its archive. Remove the link first, so that the archive cannot replace the worktree.
- A directory is where a Development link belongs. Move the directory away first.

## Tools

A tool is one `.exe` file at the root of a GitHub release archive.
Use it for a program that WinGet does not have. The `minimal` role enables ProcessCompose.

```powershell
Tools = @{
    SomeTool = @{ Enable = $true; Repo = 'owner/some-tool'; Asset = 'some-tool_windows_amd64.zip'; Executable = 'some-tool.exe' }
}
```

`lock <Tool>` pins the newest release and the SHA-256 checksum of its asset. `-Rev <tag>` selects another release.
`switch` puts the file in `~/.local/bin` and adds that directory to the User PATH.
An `upgrade system` does not change a tool, because the pin selects its version.

## Herdr

The `minimal` role supplies a workflow for parallel coding agents in separate Git worktrees:

- [Herdr](https://herdr.dev/) and Python, from WinGet.
- [Process Compose](https://github.com/F1bonacc1/process-compose), as a tool.
- [herdr-compose](https://github.com/abnertu/herdr-compose), as a source: the `pcw` command and a Herdr plugin.
- `~/.config/herdr/config.toml`, a core file. Its prefix is `alt` and the backtick key.

The `pcw` command needs the default `Target` of `Sources.HerdrCompose`.

Read the herdr-compose README to add services to a project. On Windows, run `pcw down` before you remove a worktree.

`HerdrPlugin = $true` on a source makes `switch` link its directory into the Herdr registry.
Such a source needs the package `Herdr.Herdr`.
To disable the plugin, run `herdr plugin disable herdr-compose` while Herdr runs. `switch` keeps it disabled.

To withdraw the workflow:

1. Run `herdr plugin unlink herdr-compose`.
2. Set these values:

   ```powershell
   Packages = @{ 'Herdr.Herdr' = $false; 'Python.Python.3.14' = $false }
   Sources  = @{ HerdrCompose = $false }
   Tools    = @{ ProcessCompose = $false }
   Files    = @{ '.config/herdr/config.toml' = $false; '.local/bin/pcw' = $false; '.local/bin/pcw.cmd' = $false }
   ```

The installed programs and files stay, as for each withdrawn declaration.

## Modules

A module is a PowerShell Gallery package at a pinned version.
`defaults.psd1` declares `PSReadLine` disabled. The `minimal` role enables it, and the `workstation` role inherits it.
Set `Modules = @{ PSReadLine = $false }` to withdraw it.
A module name is not a Windows device name, such as `CON`, and not `core`.

`lock <Module>` downloads the package and pins these values:

- `Version`: the Gallery package version.
- `ModuleVersion`: the version in the module manifest.
- `Sha256`: the checksum of the package.
- `Editions`: `Core`, `Desktop` or both, from `CompatiblePSEditions` of the manifest.
- `RequireLicenseAcceptance`: the license flag of the package.
- `Dependencies`: the version ranges of each dependency.

`sources.lock.json` pins the core defaults. `nacre-windows.lock.json` wins over them for the same module.
`lock` stops and keeps the lock file when a new pin is outside a dependency range.
Pin one of the two modules with `-Version`.

`build` stops for each of these errors:

- An enabled module has no pin.
- A pin requires license acceptance, and the module has no `AcceptLicense = $true`.
- A dependency is not an enabled module.
- A dependency is outside its range, or lacks an edition of the module that needs it.

`switch` installs missing module versions after the WinGet stage.
It verifies the package and publishes each version from a staging directory.
Core modules go to `Documents\PowerShell\Modules`. Desktop modules go to `Documents\WindowsPowerShell\Modules`.
Both paths follow the user's Documents folder.

`switch` stops before deployment in these cases:

- The Documents folder is invalid or unavailable.
- A module path below Documents includes a file or link in place of a directory.
- The pinned version directory exists without a regular manifest.
- A home file or source target overlaps a managed module directory.

`plan` lists missing versions and reports module issues. `checkhealth` reports missing versions and blocking issues.
For installed editions with managed modules, `checkhealth` checks the module root against the default `PSModulePath`.
Both warn about stale staging and higher installed versions. `switch` removes its stale staging directories.

## Module execution policy

`switch` checks the persistent policy of each installed PowerShell edition that has a managed module.
It sets `CurrentUser` to `RemoteSigned` for an effective local `Restricted` policy.
A `Restricted` Group Policy stops the switch.
`plan` and `checkhealth` report policy changes and blockers.
Add custom PowerShell 7 installations to PATH before you run these commands.
