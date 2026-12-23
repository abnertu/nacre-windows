# Operation

Run each command through the machine wrapper, `.\nacre.ps1`, in the machine repository.
The `nacre` function of the core profile runs the same wrapper from any directory.

## Commands

| Command | Effect |
| --- | --- |
| `build` | Evaluates the machine and prints the artifact path. |
| `plan` | Builds, then shows package drift, module installs and home changes. Changes nothing. |
| `switch` | Builds, then applies packages, modules and home files. |
| `upgrade system` | Does a `switch` and also upgrades each package without `Version` or `Hold`. |
| `checkhealth` | Reports drift and conflicts. Changes nothing. |
| `lock [<Name>...]` | Pins sources, tools and modules. A source gets the newest commit of its default branch. A tool gets the newest release. A module gets the newest stable Gallery version. |
| `lock <Source> -Rev <commit>` | Pins one source to a commit. |
| `lock <Tool> -Rev <tag>` | Pins one tool to a release. |
| `lock <Module> -Version <version>` | Pins one module to a Gallery version. |
| `upgrade self` | Pins the newest core on the lock's channel, then plans, asks and switches under it. Only the machine wrapper runs it. |
| `upgrade self -Ref <branch>` | Follows a branch, such as `main`. `-Release` returns to the newest release. |
| `upgrade self -Rev <commit>` | Pins one commit and keeps the channel. |

| Option | Effect |
| --- | --- |
| `-Yes` | In `switch` and `upgrade system`, accepts the WinGet configuration agreement and applies home files without prompts. In `upgrade self`, switches without a question. Other commands ignore it. |
| `-OverrideCore <path>` | Runs a core checkout instead of the pin, to preview core changes. Then publish the changes and run `upgrade self`. |

## Plan and switch

`plan` and `checkhealth` compare the declared packages with one `winget export`.
They report each missing package and each pinned version that differs.
`plan` shows the home diff only when chezmoi is installed.

Only `switch` runs the WinGet DSC configuration. Its first run can install the WinGet DSC processor.
`switch` converges packages first, installs module versions next and applies home files last.
[CONTEXT.md](../CONTEXT.md#deployment-flow) lists each step.

A failed switch leaves `pending.json` in place, and `checkhealth` reports it.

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

## Limits

- WinGet installers are not content-addressed. Pin a `Version` where you need a fixed release.
- `switch` ensures package presence. Only `upgrade system` upgrades.
- Sources and tools come from GitHub only.
- Disabling a declaration withdraws management only. Existing packages and module versions stay.
- The package, module and home stages run separately. A failure leaves earlier changes in place.
