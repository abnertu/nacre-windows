# Record the demo

[record-in-sandbox.ps1](record-in-sandbox.ps1) records `docs/assets/demo.gif` in Windows Sandbox on a Windows workstation.
The recording installs three packages and writes home files. Sandbox discards each of these changes when it closes.

| Scene | Tape | Speed | Story |
| --- | --- | --- | --- |
| 1 | [scene-1.tape](scene-1.tape) | 1x | `plan` lists three missing packages and the `XDG_CONFIG_HOME` change. |
| 2 | [scene-2.tape](scene-2.tape) | 10x | `switch -Yes` installs the packages and applies the home files. |
| 3 | [scene-3.tape](scene-3.tape) | 1x | `plan` reports no missing package. `Get-Content` shows one home file. |

The first `plan` shows no home diff, because Sandbox has no chezmoi before the switch.

## Requirements

- Windows 11 Pro, Enterprise or Education with the feature `Containers-DisposableClientVM`. Enable it as an administrator and restart.
- PowerShell 7 and Git.
- 8 GB of free memory and 2 GB of free disk space.
- No open Windows Sandbox. Only one can run.

The workstation needs no VHS and no ffmpeg. [tools.psd1](tools.psd1) pins each tool by address and checksum, and Sandbox installs them.

## Record

1. Commit the recorder and the tapes. Push the commit to `main`.
2. Run the recorder:

   ```powershell
   pwsh -NoProfile -File docs/assets/demo/record-in-sandbox.ps1
   ```

3. Inspect the first, the middle and the last frame of `docs/assets/demo.gif`, and the frame of each proof beat.
4. Commit `demo.gif`. Write `Recorded from commit <sha>.` in the commit body.

The recorder refuses a worktree with changes and a commit that is not on `main` of the GitHub repository.
`-Rehearse` records a commit of any pushed branch and publishes nothing. The demo machine downloads the core from GitHub, so the commit must be there.
A WinGet failure in Sandbox rejects the recording. Run the recorder again.

## What a run does

On the workstation, `record-in-sandbox.ps1` does these actions:

1. It checks the refusals.
2. It downloads the tools to a cache in the temporary directory, and checks each checksum.
3. It clones the commit, and starts Sandbox with the clone and the tools as read-only directories.
4. It waits until the setup script ends the recording and shuts Sandbox down.
5. It checks `accepted.json` and runs the identifier gate for the account and the hostname of the workstation.
6. It replaces `docs/assets/demo.gif`.

In Sandbox, [sandbox-setup.ps1](sandbox-setup.ps1) installs PowerShell 7, Git, VHS, ffmpeg, WinGet, the DSC processor and the Visual C++ runtime.
It also sets the display language to English. Then [record.ps1](record.ps1) does these actions:

1. It checks that it runs in Sandbox, with [assert-sandbox.ps1](assert-sandbox.ps1).
2. It checks each tape against the story in `record.ps1`.
3. It writes the WinGet settings: `logging.level` is `verbose`, and `network.downloader` is `wininet`.
4. It copies `templates/machine` into a new Git repository and declares the demo machine.
5. It runs `.\nacre.ps1 upgrade self -Rev <commit>` without a console, and commits the lock.
6. It runs [bootstrap.ps1](bootstrap.ps1) on the `configuration.winget` of the demo artifact. This initializes the WinGet DSC processor.
7. It runs each tape in VHS. Each tape is a new shell, as a new terminal is.
8. It joins the three scene GIFs with ffmpeg, and reads the host state.
9. It runs [collect-logs.ps1](collect-logs.ps1), also when an earlier step stopped the run.
10. It runs the gates. A failed gate renames `demo.gif` to `rejected.gif`.
11. It writes `accepted.json` when no gate failed.

The demo machine uses the `minimal` role. It withdraws each package except `Casey.Just`, `sharkdp.fd` and `twpayne.chezmoi`.
It also withdraws the sources, the tools, the PSReadLine module and the Herdr files.
Step 5 pins the core at the recorded commit. It stops after the plan, so the switch happens on camera.

Step 6 runs `winget configure show`, which applies no package. Each attempt has a limit of 240 s.
An attempt passes only when WinGet exits with 0 and the DSC executable `dsc.exe` exists in the App Execution Alias directory.
After a failed first attempt, it waits 30 s and tries once more. `verify.txt` gets a `NOTE:` line for the failed first attempt.
When both attempts fail, the recorder stops before the first tape. `verify.txt` gets the `result:` line of `bootstrap.log`.

Scene 2 has `Set PlaybackSpeed 10`. Its `TypingSpeed` and each `Sleep` are ten times their 1x value, so the typed command stays readable.
No frame is cut or edited.

## Gates

The hidden first line of each tape runs [session.ps1](session.ps1).
It starts a PowerShell transcript and writes the exit status of each typed command to `status.tsv`.

- **Tapes.** The hidden entry line comes first. Each visible typed line is a command of the story.
- **Clean tree.** The machine repository has no uncommitted change after the bootstrap and after each tape.
- **Statuses.** Each typed command ended with status 0.
- **Story.** The transcript holds each command with its expected lines. The first plan lists only the three packages as missing, and the last plan lists no change.
- **Identifiers.** The transcript, the three `scene-N.ascii` files, `bootstrap.log` and each file in `winget-logs/` and `events/` hold none of the patterns below.
- **Host state.** The three commands are on the persistent PATH, WinGet lists the packages, and the home files and the receipt exist.
- **Budget.** `demo.gif` is 1200x600, at most 40 s long and at most 2 MB.
- **Workstation identifiers.** No text file of the output holds the home path or the hostname of the workstation, or its account as `<account>@` or `\<account>`.

The identifier gate searches for these patterns, with the account that owns the repository:

- `-dirty`
- `/home/<account>` and `C:\Users\<account>`
- `<account>@`
- An email address other than `git@<host>`

The last gate runs on the workstation. It reads the names there at run time and reports only the kind of a hit.
No gate has an exception list.

## Limits

- The visible account is `WDAGUtilityAccount`, the account of Windows Sandbox.
- Sandbox has no WinGet and no Store, so the setup installs WinGet and the DSC processor before the recording.
- The setup also installs the Visual C++ runtime, a dependency of `sharkdp.fd`. Its installer needs about 4 minutes in Sandbox.
- The transcript holds each line that PowerShell writes, but only the last screen of a native command, such as `winget configure`.
- A `scene-N.ascii` file holds one screen for each tape command. So no file holds the whole WinGet output of the switch.

The run prints its output directory in the temporary directory. Do not publish its logs, because they can hold account identifiers. It also holds these files:

- `sandbox.log` and `record.log`: the steps of the setup, and the console output of the recorder.
- `bootstrap.log`: the output, the exit code and the duration of each bootstrap attempt, and a last `result:` line.
- `winget-logs/`: each file of the WinGet log directory since the start of the run. The `Logs` line of `winget --info` names the directory.
- `events/`: the events of `Microsoft-Windows-AppXDeploymentServer/Operational` since the start, and of each AppX, AppInstaller, WinGet or DesiredState channel that has one. `channels.txt` lists the matching channels.
- `verify.txt`: the commit, the host state, each note and each reason for a rejection. A stopped run writes it too.
