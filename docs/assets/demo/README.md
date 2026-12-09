# Record the demo

The `Record Demo` workflow records `docs/assets/demo.gif` on a GitHub-hosted Windows runner.
[record.ps1](record.ps1) installs three packages and writes home files there. It refuses to run outside GitHub Actions.

| Scene | Tape | Speed | Story |
| --- | --- | --- | --- |
| 1 | [scene-1.tape](scene-1.tape) | 1x | `plan` lists three missing packages and the `XDG_CONFIG_HOME` change. |
| 2 | [scene-2.tape](scene-2.tape) | 10x | `switch -Yes` installs the packages and applies the home files. The WinGet DSC processor is already installed. |
| 3 | [scene-3.tape](scene-3.tape) | 1x | `plan` reports no missing package. `Get-Content` shows one home file. |

The first `plan` shows no home diff, because the runner has no chezmoi before the switch.

## Record

1. Commit the recorder, the tapes and the workflow. Push the commit to `main`.
2. Start the workflow and wait for it:

   ```bash
   gh workflow run record-demo.yml --ref main
   gh run watch "$(gh run list --workflow record-demo.yml --limit 1 --json databaseId --jq '.[0].databaseId')"
   ```

3. Download the `recording` artifact with `gh run download <run id> --name recording`.
4. Search `transcript.txt` and each `scene-N.ascii` for `@<hostname>`, with the hostname of your machine.
5. Inspect the first, the middle and the last frame of `demo.gif`.
6. Copy `demo.gif` to `docs/assets/demo.gif` and commit it.
7. Write `Recorded from commit <sha>.` in the commit body, with the commit in `verify.txt`.

The workflow has no other trigger, and it stops on a ref other than `main`.
A WinGet failure on the runner rejects the recording. Start the workflow again.
The hidden bootstrap covers only the first initialization of the WinGet DSC processor. The recorded switch initializes the configuration system again, and it can still fail.
It pins [VHS](https://github.com/charmbracelet/vhs) 2.0.0 by checksum. Chocolatey supplies ffmpeg, and `verify.txt` records its version.

## What a run does

1. It checks each tape against the story in `record.ps1`.
2. It sets `logging.level` to `verbose` in the WinGet settings file. Each later WinGet call of the job logs at that level.
3. It copies `templates/machine` into a new Git repository and declares the demo machine.
4. It runs `.\nacre.ps1 upgrade self -Rev <commit>` without a console, and commits the lock.
5. It runs [bootstrap.ps1](bootstrap.ps1) on the `configuration.winget` of the demo artifact. This installs the WinGet DSC processor.
6. It runs each tape in VHS. Each tape is a new shell, as a new terminal is.
7. It joins the three scene GIFs with ffmpeg, and reads the host state.
8. It runs [collect-logs.ps1](collect-logs.ps1), also when an earlier step stopped the run. It copies the WinGet logs and exports the event logs independently, and reports each error after both.
9. It runs the gates. A failed gate renames `demo.gif` to `rejected.gif`, and the job fails.

The demo machine uses the `minimal` role. It withdraws each package except `Casey.Just`, `sharkdp.fd` and `twpayne.chezmoi`.
It also withdraws the Neovim source and the PSReadLine module.
Step 4 pins the core at the recorded commit. It stops after the plan, so the switch happens on camera.

Step 5 runs `winget configure show`, which applies no package. Each attempt has a limit of 240 s.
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
- **Story.** The transcript holds each command with its expected lines. The last plan lists no change.
- **Identifiers.** The transcript, the three `scene-N.ascii` files, `bootstrap.log` and each file in `winget-logs/` and `events/` hold none of the patterns below.
- **Host state.** The three commands are on the persistent PATH, WinGet lists the packages, and the home files and the receipt exist.
- **Budget.** `demo.gif` is 1200x600, at most 40 s long and at most 2 MB.

The identifier gate searches for these patterns, with the account that owns the repository:

- `-dirty`
- `/home/<account>` and `C:\Users\<account>`
- `<account>@`
- An email address other than `git@<host>`

It has no exception list. The runner does not know the maintainer's hostname, so step 4 of the procedure searches for it.

## Limits

The transcript holds each line that PowerShell writes. It holds only the last screen of a native command, such as `winget configure`.
A `scene-N.ascii` file holds one screen for each tape command. So no file holds the whole WinGet output of the switch.
The visible account is `runneradmin`, the account of the hosted runner.

The artifact also holds these files:

- `bootstrap.log`: the output, the exit code and the duration of each bootstrap attempt, and a last `result:` line.
- `winget-logs/`: each file of the WinGet log directory since the start of the run. The `Logs` line of `winget --info` names the directory.
- `events/`: the events of `Microsoft-Windows-AppXDeploymentServer/Operational` since the start, and of each AppX, AppInstaller, WinGet or DesiredState channel that has one. `channels.txt` lists the matching channels.
- `verify.txt`: the commit, the host state, each note and each reason for a rejection. A stopped run writes it too.
