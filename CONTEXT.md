# Composition model

Vitra evaluates machine policy into a fixed artifact. `switch` converges packages first. It installs module versions next. It applies home files from the same artifact last.

| Boundary | Owner | Contract |
| --- | --- | --- |
| Public policy | `defaults.psd1`, `lib/configuration.ps1` | Settings, types and defaults |
| Role | `roles/` | `minimal` and `workstation` baselines; `workstation` extends `minimal` |
| Machine | A separate repository based on `templates/machine/` | Role, overrides, personal home files and pins |
| Packages | WinGet DSC v3 | Presence, optional versions, holds and upgrades with `upgrade system` |
| Home | chezmoi | Static files, pinned source archives and pinned tools |
| Gallery modules | Vitra | CurrentUser module versions and staging directories |
| Development links | Vitra | Junctions from source targets to local worktrees |
| Herdr plugins | Vitra | Links from the Herdr registry to source targets |
| User PATH | Vitra | The entry `~/.local/bin` only |
| Runtime preparation | Operator | Credentials, `$PROFILE` lines, Git identity and mutable data |

## Evaluation

`Resolve-VitraConfiguration` merges `defaults.psd1`, the role chain and `machine.psd1`. A later layer replaces a value and merges a map key by key. Each layer is validated before the merge.

`Invoke-VitraBuild` writes the artifact to `%LOCALAPPDATA%\vitra\builds\<id>`. The identifier hashes the receipt. The receipt holds the resolved configuration, the source, tool and module pins, and the hash of each output. Equal inputs give the same artifact on Windows PowerShell 5.1 and PowerShell 7.

## Ownership

Each target has one owner: the core, the machine, a source or a tool. A conflict in declared home targets stops the build. Preflight checks module ownership against the resolved host paths. A machine takes over a core file only after `Files` withdraws it.

## Deployment flow

1. Build the artifact.
2. Preflight source targets, module paths and `XDG_CONFIG_HOME`. Stop before deployment when a target is unsafe or the variable has another value.
3. With `-Yes`, copy each declared home file, tool and source directory that the host has and Vitra did not write, to `originals\<time>\`. Name each tool and source directory in `taken.json`. Write `pending.json`.
4. Declare `XDG_CONFIG_HOME`.
5. Query WinGet, and configure only the packages that differ. When a query fails twice, configure every package. Record each version that changed in `changes\<time>.json`.
6. Add `~/.local/bin` to the User PATH. Add new persistent PATH entries to the process.
7. Remove stale module staging directories. Install missing module versions.
8. Withdraw: delete each home file and each Development link of the last switch that the artifact no longer declares, while the host has it unchanged and an earlier artifact holds its content. `withdrawn.json` holds the intent first. Check the source targets again.
9. Make the Development junctions. Write each home file again that a withdrawal deleted and that the artifact declares. Then apply the chezmoi source.
10. Link the Herdr plugins. Keep a disabled plugin disabled.
11. Write the generation and `current.json`. Remove `pending.json`.

`switch`, `rollback` and `uninstall -Yes` hold one lock of the state directory from start to end. A second run waits.
Each record replaces its file in one step, so a crash leaves the earlier record.

A failure leaves `pending.json` in place, and `checkhealth` reports it. The stages share no rollback transaction.

`generations\<n>.json` holds the artifact identifier, the revision and the time of a completed switch.
A switch to the artifact of the newest generation adds none.
`rollback` checks the artifact of a generation against its receipt, and starts at step 2 with it. The present core applies it.
A change of the receipt format needs a new schema version, because an older artifact would otherwise be read wrongly.

The policy preflight checks each installed edition that has a pinned module.
After the PATH refresh, `switch` checks again. It sets `CurrentUser` to `RemoteSigned` where the local policy is `Restricted`, then installs modules.

## Pins

The machine wrapper pins the core in `vitra.lock.json` with `upgrade self`. It verifies each cached core against the pin before it runs it. The core pins its default sources, tools and modules in `sources.lock.json`.

- A source pin holds a commit and the SHA-256 of its GitHub archive. The machine lock wins for a source with the same `Repo`.
- A tool pin holds a release tag, the name of an asset and its SHA-256. The machine lock wins for a tool with the same `Repo` and `Asset`.
- A module pin holds a Gallery version, its `ModuleVersion`, the SHA-256 of the package, its editions, its license flag and its dependency ranges. The machine lock wins for the same module Id.

`build` checks that the module pins are consistent. `lock` checks the dependency ranges of each new module pin before it writes.
