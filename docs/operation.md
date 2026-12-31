# Operation

The [CLI reference](reference/cli.md) lists each command and option. This guide gives their behavior beyond `vitra help`.

## Deploy a change

1. Edit `machine.psd1` or `files/`.
2. Run `vitra plan`. Review the changes.
3. Run `vitra switch`.
4. Commit the change.

`plan` prints one line for each resource that `switch` would change. `vitra help` names the markers.
`plan -Verbose` adds the home diff of chezmoi. The diff shows the content of files on the host, so it can show a secret, such as a key in a profile.
The last line counts the `+` and `~` lines as changes, and the `=` lines as unchanged.
`switch` stops at a `!` line before it changes the host. `upgrade self` stops after such a plan and does not ask.
A source archive is one line, with the number of its entries that differ.
A home file that you edited on the host has the note `edited on this host since the last apply`. One from before Vitra has `on this host before Vitra`.
`plan` lists and counts home files only when chezmoi is installed.
`plan`, `switch` and `upgrade` print the path of the artifact only with `-Verbose`, or when the command fails.
After a complete run, `upgrade system` prints the findings of `checkhealth` about the environment: `config`, `path`, `herdr`, `env` and `commands`. It prints nothing for a healthy host, and its exit status stays.
`switch -Verbose` gives `--verbose` to `chezmoi apply`, which prints each change as a diff. That diff can show a secret too.
It gives `--verbose-logs` to `winget configure`. WinGet then writes more to the files in its `Logs` directory.
`switch` also corrects a wrong pinned version. [CONTEXT.md](../CONTEXT.md#deployment-flow) lists each step.

`switch` and `upgrade system` ask WinGet which packages differ, and give only those to WinGet DSC.
When no package differs, WinGet DSC does not run, and the package stage needs 5 to 10 s.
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

The `wsl` line comes only when an enabled package needs WSL 2, such as `RedHat.Podman` of the `workstation` role.
It warns when WSL is not installed, is older than 2.5.1, or when the Virtual Machine Platform of Windows is off, and gives the command.
The check runs no `wsl.exe` and changes nothing. With another Podman provider, such as `hyperv`, it asks nothing of WSL and does not check that provider.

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

## Copies of replaced home files

A declared home file can be on the host with a content that Vitra did not write: it was there before, or you edited it. `plan` says so in the line of the file.
The same holds for a tool, and for the directory of a source archive such as `~/.config/nvim`, that was there before the first switch.

- `switch` in a terminal lets chezmoi ask before it replaces the file.
- `switch` without a terminal stops before the first change, and names the file. It also stops for a declared file that you deleted.
- `switch -Yes` asks no question. It copies the file or the directory first, and then replaces it. It also writes a declared file again that you deleted.

The copies go to `%LOCALAPPDATA%\vitra\originals\<time>\`, under the name of the target. `switch` prints the directory and the names, never the content.
`switch` stops before the first change when it cannot read a file or write its copy, for example while a program holds the file.
Vitra never deletes a copy, and `uninstall` keeps the directory. Delete it yourself.
A copy of a directory leaves out each link in it, and `switch` names each one.
A switch copies a tool or a source directory one time. `taken.json` in the state directory names what Vitra took over.
A switch that fails before its end makes no second copy at the next attempt.

## Withdraw a home file or a link

`switch` and `rollback` delete what Vitra made and the declaration no longer holds:

- A home file of `files/` or of the core, when its content is still the one that the last switch applied.
- A Development link, when it still points at the declared worktree. The worktree stays.

`plan` shows each one first, with `withdrawn`. A file that you edited stays, and `plan` and `switch` print a line for it. Delete it yourself.
A file that Vitra cannot read or delete stays too, for example while a program holds it.
`checkhealth` names it in a `note` line until it goes.
Vitra deletes no directory, and no file below a link.
When no earlier artifact in `builds` holds the content of a file, Vitra keeps the file and says so, because no rollback could write it again.
When `withdrawn.json` in the state directory cannot be read, each command names it and stops. Delete that record, then run the command again.
A later `switch` or `rollback` to a declaration with the file writes it again.
A package, a module version, a tool and a source directory stay after a withdrawal. `uninstall` deletes none of them.

## Return to an earlier state

Each completed switch to another artifact is a generation. `generations` lists them.
`rollback` applies the artifact of an earlier generation again, and that becomes the newest generation:

- It installs missing packages and corrects pinned versions. It downgrades no other package, because WinGet keeps no earlier version.
- It withdraws as `switch` does: see [Withdraw a home file or a link](#withdraw-a-home-file-or-a-link). It keeps each tool and each source directory.
- It stops before the first change when a file of the artifact changed.
- With the number of the newest generation, it applies that artifact again after a failed switch.

The machine repository does not change. The next `switch` applies the present declaration again.
To keep the earlier state, also revert the commit in the machine repository.

`changes` shows what the last package run installed, upgraded or removed. `changes 2026-01-31` shows each run since that time.
It knows only the runs of `switch`, `rollback` and `upgrade system` since version 0.3.0.

## Upgrade PowerShell

WinGet offers `Microsoft.PowerShell` as an MSIX package. `upgrade system` can upgrade that package from inside its own `pwsh`:

- The running `pwsh` stays open and keeps the old version.
- The next `pwsh` that you start has the new version.
- Until then, `packages` can still show the old version.
- `changes` never shows this upgrade, because WinGet lists the old version at the end of the run.

With a copy from the MSI installer, `winget upgrade` stops with exit code -1978335189, because the install technology differs.
Withdraw the package in `machine.psd1`, or uninstall the MSI copy first.

## Stop managing a host

`uninstall` shows what it deletes and what stays. `uninstall -Yes` then deletes the state of Vitra, with each generation.
Each program and each configuration still works. The output gives the way to remove each kind of item that stays.

## Upgrade the core

`upgrade self` reads the channel from `Core.Ref` in `vitra.lock.json`.
`Ref` names a branch or a tag. Without `Ref`, it follows `main`. `-Ref <name>` changes the channel.

1. It prints the old and the new revision.
2. It runs `plan`.
3. In a console, it asks and then switches with `-Yes`. Without a console, it stops after the plan.

The machine wrapper `vitra.ps1` is a copy of `templates/machine/vitra.ps1`. The core cannot update it.
When you adopt a core, copy its wrapper into the machine repository first. An old wrapper has no `upgrade self`.
Get the wrapper from one of these places:

- `%LOCALAPPDATA%\vitra\core\<rev>\templates\machine\vitra.ps1`, after a run of the pinned core.
- `https://raw.githubusercontent.com/abnertu/vitra/<rev>/templates/machine/vitra.ps1`.

The [install script](../install.ps1) runs the template wrapper of `main`, so an old machine wrapper does not stop the upgrade.

## Ownership

Each task has one owner:

| Task | Owner |
| --- | --- |
| Package presence, versions and upgrades | WinGet DSC v3 |
| Home files, source archives and tools | chezmoi |
| Installed Gallery module versions and their staging directories | Vitra |
| `XDG_CONFIG_HOME`, the User PATH entry `~/.local/bin`, links of Herdr plugins, Development junctions, and the artifacts and receipts in `%LOCALAPPDATA%\vitra` | Vitra |
| Other PATH entries | Package installers. Vitra only reads them. |
| `$PROFILE` lines, Git identity in `~/.gitconfig`, credentials and mutable data | The operator |

## Recovery

| Result | Next step |
| --- | --- |
| `winget configure` failed | Run `winget --info`. Read the newest files in its `Logs` directory. Then run `switch` again. |
| `checkhealth` reports an interrupted switch | Fix the reported cause. Then run `switch` again. |
| The WinGet agreement was declined | `switch` exits with 1. It installed no package and wrote no home file. Run it again and accept, or add `-Yes`. |
| A command says that another Vitra run uses a path | It continues when that run ends. Look for an installer that waits for an answer. |
| A setting was renamed | Use the name in the error message. |

A failed switch leaves `pending.json` in place. The next complete switch removes it.

## Differences from Forma

- `switch` installs missing packages. In Forma, only `upgrade system` installs packages.
- `rollback` does not downgrade packages without a declared `Version`.
- `changes` compares the installed packages before and after WinGet DSC, because WinGet has no transaction log.
- `uninstall` without `-Yes` only shows its result.
- `forget` does not exist. It removes one item from the receipt of Forma, and Vitra keeps no such receipt for each item.
- `lock` pins sources, tools and modules. In Forma, the flake lock pins them.

## Limits

- WinGet installers are not content-addressed. Pin a `Version` where you need a fixed release.
- Sources and tools come from GitHub only.
- Disabling a declaration withdraws management only. Existing packages and module versions stay.
- The package, module and home stages run separately. A failure leaves earlier changes in place.
