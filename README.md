<!-- Markdown has no centered block and no image width. -->
<!-- rumdl-disable MD033 MD041 -->
<div align="center">

<img src="docs/assets/mascot.svg" width="120" alt="The mascot of Vitra, an animal of window glass">

# Vitra

Declare an existing Windows machine in one PowerShell data file.

[![Validate](https://github.com/abnertu/vitra/actions/workflows/validate.yml/badge.svg?branch=main)](https://github.com/abnertu/vitra/actions/workflows/validate.yml?query=branch%3Amain) [![PowerShell](https://img.shields.io/badge/PowerShell-5.1%2B-blue)](https://microsoft.com/PowerShell)

</div>
<!-- rumdl-enable MD033 MD041 -->

![A plan with three missing packages, a switch that installs them, and a plan with no missing package](docs/assets/demo.gif)

The switch plays at 10x.

## What it does

- A machine repository declares only what differs from the defaults and its role.
- `build` evaluates the machine into a static artifact: a WinGet DSC v3 document and a chezmoi source.
- `plan` shows the packages that differ, the module installs and the home changes. It changes no package and no home file.
- `switch` builds the artifact and applies it. It asks WinGet for the packages that differ, and gives only those to WinGet DSC.
- Each target has one owner. WinGet DSC owns packages, and chezmoi owns home files.

## Install

Requirements:

- Windows 10 1809 or later, or Windows 11.
- [WinGet](https://github.com/microsoft/winget-cli) 1.11 or later.
- [Git](https://git-scm.com/).

Each role installs [chezmoi](https://www.chezmoi.io/).

Read [the install script](install.ps1). Then run it, also to upgrade:

```powershell
irm https://raw.githubusercontent.com/abnertu/vitra/main/install.ps1 | iex
```

| Checkout (`VITRA_DIR`, else `~/.config/vitra`) | Action |
| --- | --- |
| Holds `machine.psd1`, at its root or in `windows/` | Runs `upgrade self` for that machine. |
| Absent or empty, `VITRA_REPO` set | Clones `VITRA_REPO`, then runs `upgrade self`. |
| Absent or empty | Creates a machine repository from the template on `main`, then runs `upgrade self`. |

The script warns when the machine's `vitra.ps1` differs from the template on `main`.
Set `VITRA_YES=1` to switch without a question.
Set up the credentials for a private `VITRA_REPO` first:

```powershell
$env:VITRA_REPO = 'git@github.com:you/machines.git'; irm https://raw.githubusercontent.com/abnertu/vitra/main/install.ps1 | iex
```

To start a machine repository by hand:

1. Copy `templates/machine` into a Git repository.
2. Edit `machine.psd1`. Remove each setting that you keep at its default.
3. Pin the newest core on `main`. This also plans and asks before it switches:

   ```powershell
   .\vitra.ps1 upgrade self
   ```

On a new host, clone the machine repository and run `.\vitra.ps1 switch`.
The wrapper downloads the pinned core and verifies its SHA-256 checksum.

If the local policy is `Restricted`, start the first switch from the Git checkout in a `RemoteSigned` process:

```powershell
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\vitra.ps1 switch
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
.\vitra.ps1 plan
.\vitra.ps1 switch
```

`plan` lists each package that is missing or has a wrong version, each module install and each home file that differs.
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

Vitra is free software under the GNU General Public License, version 3 or (at your option) any later version (GPL-3.0-or-later). See [LICENSE](LICENSE).
