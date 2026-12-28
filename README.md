# nacre-windows

Declare an existing Windows machine in one PowerShell data file.

[![Validate](https://github.com/abnertu/nacre-windows/actions/workflows/validate.yml/badge.svg?branch=main)](https://github.com/abnertu/nacre-windows/actions/workflows/validate.yml?query=branch%3Amain) [![PowerShell](https://img.shields.io/badge/PowerShell-5.1%2B-blue)](https://microsoft.com/PowerShell)

![A plan with three missing packages, a switch that installs them, and a plan with no missing package](docs/assets/demo.gif)

The switch plays at 10x.

## What it does

- A machine repository declares only what differs from the defaults and its role.
- `build` evaluates the machine into a static artifact: a WinGet DSC v3 document and a chezmoi source.
- `plan` shows package drift, module installs and home changes. It changes nothing.
- `switch` applies that artifact. It asks WinGet for the packages that differ, and evaluates no declaration again.
- Each target has one owner. WinGet DSC owns packages, and chezmoi owns home files.

## Install

Requirements:

- Windows 10 1809 or later, or Windows 11.
- [WinGet](https://github.com/microsoft/winget-cli) 1.11 or later.
- [Git](https://git-scm.com/).

Each role installs [chezmoi](https://www.chezmoi.io/).

Read [the install script](install.ps1). Then run it, also to upgrade:

```powershell
irm https://github.com/abnertu/nacre-windows/releases/latest/download/install.ps1 | iex
```

| Checkout (`NACRE_DIR`, else `~/.config/nacre`) | Action |
| --- | --- |
| Holds `machine.psd1`, at its root or in `windows/` | Runs `upgrade self` for that machine. |
| Absent or empty, `NACRE_REPO` set | Clones `NACRE_REPO`, then runs `upgrade self`. |
| Absent or empty | Creates a machine repository from the release's template, then runs `upgrade self`. |

The script warns when the machine's `nacre.ps1` differs from the release's template.
Set `NACRE_YES=1` to switch without a question.
Set up the credentials for a private `NACRE_REPO` first:

```powershell
$env:NACRE_REPO = 'git@github.com:you/machines.git'; irm https://github.com/abnertu/nacre-windows/releases/latest/download/install.ps1 | iex
```

To start a machine repository by hand:

1. Copy `templates/machine` into a Git repository.
2. Edit `machine.psd1`. Remove each setting that you keep at its default.
3. Pin the newest core release. This also plans and asks before it switches:

   ```powershell
   .\nacre.ps1 upgrade self
   ```

On a new host, clone the machine repository and run `.\nacre.ps1 switch`.
The wrapper downloads the pinned core and verifies its SHA-256 checksum.

If the local policy is `Restricted`, start the first switch from the Git checkout in a `RemoteSigned` process:

```powershell
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\nacre.ps1 switch
```

## Usage

Declare the machine in `machine.psd1`:

```powershell
@{
    SchemaVersion = 1
    Role          = 'minimal'
    Packages      = @{ 'Obsidian.Obsidian' = $true }
}
```

Preview the changes, then apply them:

```powershell
.\nacre.ps1 plan
.\nacre.ps1 switch
```

`plan` lists each missing package, each module install and the home diff.
`switch` installs the packages, then the modules, then the home files.
`switch` changes an installed package only when its version is not the declared `Version`. `upgrade system` also upgrades the others.
`checkhealth` reports problems, and `packages` lists each package with its state.
`rollback` applies an earlier switch again, and `uninstall` stops managing the host.

## Documentation

| Guide | Content |
| --- | --- |
| [Configuration](docs/configuration.md) | Packages, home files, sources, tools, Herdr, modules and the execution policy. |
| [Operation](docs/operation.md) | Deploy, inspect, roll back, upgrade the core, uninstall, recover, ownership and limits. |
| [Composition model](CONTEXT.md) | Boundaries, evaluation, the deployment flow and pins. |
| [Demo recorder](docs/assets/demo/README.md) | How Windows Sandbox records the GIF, and the gates. |

The [setting](docs/reference/settings.md), [package](docs/reference/packages.md) and [CLI](docs/reference/cli.md) references are generated from the code.

## License

Copyright (C) 2026 abner.

nacre-windows is free software under the GNU General Public License, version 3 or (at your option) any later version (GPL-3.0-or-later). See [LICENSE](LICENSE).
