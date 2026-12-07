# Record the demo

The `Record Demo` workflow records `docs/assets/demo.gif` on a GitHub-hosted Windows runner.
[record.ps1](record.ps1) installs three packages and writes home files there. It refuses to run outside GitHub Actions.

| Scene | Tape | Speed | Story |
| --- | --- | --- | --- |
| 1 | [scene-1.tape](scene-1.tape) | 1x | `plan` lists three missing packages and the `XDG_CONFIG_HOME` change. |
| 2 | [scene-2.tape](scene-2.tape) | 10x | `switch -Yes` installs the packages and applies the home files. |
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
It pins [VHS](https://github.com/charmbracelet/vhs) 2.0.0 by checksum. Chocolatey supplies ffmpeg, and `verify.txt` records its version.

## What a run does

1. It checks each tape against the story in `record.ps1`.
2. It copies `templates/machine` into a new Git repository and declares the demo machine.
3. It runs `.\nacre.ps1 upgrade self -Rev <commit>` without a console, and commits the lock.
4. It runs each tape in VHS. Each tape is a new shell, as a new terminal is.
5. It joins the three scene GIFs with ffmpeg.
6. It runs the gates. A failed gate renames `demo.gif` to `rejected.gif`, and the job fails.

The demo machine uses the `minimal` role. It withdraws each package except `Casey.Just`, `sharkdp.fd` and `twpayne.chezmoi`.
It also withdraws the Neovim source and the PSReadLine module.
Step 3 pins the core at the recorded commit. It stops after the plan, so the switch happens on camera.

Scene 2 has `Set PlaybackSpeed 10`. Its `TypingSpeed` and each `Sleep` are ten times their 1x value, so the typed command stays readable.
No frame is cut or edited.

## Gates

The hidden first line of each tape runs [session.ps1](session.ps1).
It starts a PowerShell transcript and writes the exit status of each typed command to `status.tsv`.

- **Tapes.** The hidden entry line comes first. Each visible typed line is a command of the story.
- **Clean tree.** The machine repository has no uncommitted change before the first tape and after each tape.
- **Statuses.** Each typed command ended with status 0.
- **Story.** The transcript holds each command with its expected lines. The last plan lists no change.
- **Identifiers.** The transcript and the three `scene-N.ascii` files hold none of the patterns below.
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
