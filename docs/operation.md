# Operation

Run each command through the machine wrapper, `.\nacre.ps1`, in the machine repository.
The `nacre` function of the core profile runs the same wrapper from any directory.

The [CLI reference](reference/cli.md) lists each command and option. This guide gives their behavior beyond `nacre help`.

## Deploy a change

1. Edit `machine.psd1` or `files/`.
2. Run `nacre plan`. Review the changes.
3. Run `nacre switch`.
4. Commit the change.

`plan` shows the home diff only when chezmoi is installed.
`switch` converges packages first, installs module versions next and applies home files last.
[CONTEXT.md](../CONTEXT.md#deployment-flow) lists each step.

`switch` installs a missing package and corrects a wrong pinned version. It ignores a newer version.
`upgrade system` also upgrades each package without `Version` or `Hold`.

Both commands ask WinGet which packages differ, and give only those to WinGet DSC.
When no package differs, WinGet DSC does not run, and the package stage needs about 10 s.
WinGet DSC needs about 9 s for each package that differs, and the time of its installer.
When a WinGet query fails twice, WinGet DSC checks every declared package.
The first run of WinGet DSC can install its processor.

Before WinGet starts, the command lists each change with a number. WinGet then shows the number of the current package.
An installer can ask for elevation in a window behind the terminal. The run waits until you answer.
When you decline, that package fails and the others continue. Run the command again for the packages that still differ.

To try a local core, add `-OverrideCore <path>`. Then publish the change and run `upgrade self`.

## Inspect the machine

`checkhealth` prints an `ok` line for each healthy check, and one line for each finding of the others:

| Line | Meaning |
| --- | --- |
| `ok` | The check found no problem. |
| `note` | Advice. It does not change the exit code. |
| `warn` | A problem that needs attention. The command exits 1. |

An outdated package is no problem, because only `upgrade system` acts on it. `packages` shows it as `outdated`.

`packages` gives each package one of these states:

| State | Meaning |
| --- | --- |
| `installed` | Installed, and current unless `Version` or `Hold` keeps it. |
| `outdated` | `upgrade system` upgrades it. |
| `different` | The installed version is not the declared `Version`. `switch` corrects it. |
| `missing` | `switch` installs it. |
| `withdrawn` | The machine withdrew a package of its role. |
| `unmanaged` | WinGet lists it, and no layer declares it. |

WinGet does not list each program and cannot read each version. An unknown version shows as `unknown`.

## Upgrade the core

`upgrade self` reads the channel from `Core.Ref` in `nacre-windows.lock.json`.
Without `Ref`, it follows the newest release and refuses a pin that is ahead of that release.

1. It prints the old and the new revision.
2. It runs `plan`.
3. In a console, it asks and then switches with `-Yes`. Without a console, it stops after the plan.

The machine wrapper `nacre.ps1` is a copy of `templates/machine/nacre.ps1`. The core cannot update it.
When you adopt a core, copy its wrapper into the machine repository first. An old wrapper has no `upgrade self`.
Get the wrapper from one of these places:

- `%LOCALAPPDATA%\nacre-windows\core\<rev>\templates\machine\nacre.ps1`, after a run of the pinned core.
- `https://raw.githubusercontent.com/abnertu/nacre-windows/<rev>/templates/machine/nacre.ps1`.

The [install script](../install.ps1) runs the newest release's template wrapper, so an old machine wrapper does not stop the upgrade.

## Ownership

Each task has one owner:

| Task | Owner |
| --- | --- |
| Package presence, versions and upgrades | WinGet DSC v3 |
| Home files, source archives and tools | chezmoi |
| Installed Gallery module versions and their staging directories | nacre-windows |
| `XDG_CONFIG_HOME`, the User PATH entry `~/.local/bin`, links of Herdr plugins, Development junctions, and the artifacts and receipts in `%LOCALAPPDATA%\nacre-windows` | nacre-windows |
| Other PATH entries | Package installers. nacre-windows only reads them. |
| `$PROFILE` lines, Git identity in `~/.gitconfig`, credentials and mutable data | The operator |

## Recovery

| Result | Next step |
| --- | --- |
| `winget configure` failed | Run `winget --info`. Read the newest files in its `Logs` directory. Then run `switch` again. |
| `checkhealth` reports an interrupted switch | Fix the reported cause. Then run `switch` again. |
| The WinGet agreement was declined | Run `switch` again and accept it, or add `-Yes`. Nothing changed. |
| A setting was renamed | Use the name in the error message. |

A failed switch leaves `pending.json` in place. The next complete switch removes it.

## Differences from nacre

- `switch` installs missing packages. In nacre, only `upgrade system` installs packages.
- WinGet has no transaction log and no pinned archive. So `changes`, `generations`, `rollback` and `uninstall` do not exist here.
- `lock` pins sources, tools and modules. In nacre, the flake lock pins them.

## Limits

- WinGet installers are not content-addressed. Pin a `Version` where you need a fixed release.
- `switch` ensures package presence. Only `upgrade system` upgrades.
- Sources and tools come from GitHub only.
- Disabling a declaration withdraws management only. Existing packages and module versions stay.
- The package, module and home stages run separately. A failure leaves earlier changes in place.
