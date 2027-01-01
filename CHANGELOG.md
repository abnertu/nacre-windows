# Changelog

All notable changes to this project are documented in this file.
The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Changed

- **Breaking:** the project nacre-windows is now Vitra, and the command `nacre` is now `vitra`. No old name works.
- **Breaking:** the hints for an earlier version are gone. `doctor` and `Settings.Doctor` fail as each unknown name does, and a `home` directory in the machine repository is ignored.
- **Breaking:** the machine wrapper is `vitra.ps1`, and the machine lock is `vitra.lock.json`. A wrapper `nacre.ps1` cannot run this core.
- **Breaking:** the default checkout is `~/.config/vitra`, and the state directory is `%LOCALAPPDATA%\vitra`. Move both before the first run, or the host starts without its generations.
- **Breaking:** the environment variables `NACRE_DIR`, `NACRE_REPO` and `NACRE_YES` are now `VITRA_DIR`, `VITRA_REPO` and `VITRA_YES`.
- **Breaking:** the install script and `upgrade self` without `Core.Ref` follow `main`, not the newest release. `Core.Ref` and `-Ref` also take a tag. `-Release` is gone.
- **Breaking:** `plan` stops at `-Yes`. It accepted the option for wrappers that cannot run this core.
- `plan`, `switch` and `upgrade` print the artifact path only with `-Verbose`, or when the command fails.
- `plan` prints one line with a marker for each change: `+` adds, `~` changes, `!` stops `switch`, and `-` is a note. Each home file and each source archive has a line. The sentences `Switch sets`, `Switch adds`, `Switch installs` and `Switch stops:` are gone.
- **Breaking:** `plan` exits with 1 when it has a `!` line. It exited with 0. `upgrade self` then stops after the plan and does not ask.
- **Breaking:** `switch` and `rollback` delete a home file and a Development link that the last switch made and that the declaration no longer holds. They delete it only while the host has it unchanged, and `plan` shows it first. An edited file stays, with a line. Packages, module versions, tools and source directories stay as before. A rollback deleted nothing.
- **Breaking:** `plan` prints the home diff of chezmoi only with `-Verbose`. The diff shows the content of files on the host, which can hold a secret. The marked lines name each file that differs.
- `install.ps1` prints `VITRA_REPO` without the user and the password of its URL.
- `switch -Yes` copies each home file, tool and source directory that it replaces and that Vitra did not write to `%LOCALAPPDATA%\vitra\originals`, and prints the directory. Without a copy, it changes nothing.
- **Breaking:** `switch` exits with 1 when the WinGet configuration agreement is declined. It exited with 0, and `install.ps1` then reported success.
- `switch` without `-Yes` and without a terminal stops before the first change at a home file that is not as Vitra made it. It failed in chezmoi after the package stage. `switch -Yes` replaces such a file after the copy, and writes a deleted one again. `plan` marks the file.
- `checkhealth` names each withdrawn home file that stays because it was edited, in a `note` line.
- Each download of `lock`, `switch` and `upgrade self` in the core has a time limit for the whole answer, and tries again after a lost connection or a busy server. A wrong name fails at once.
- With `GITHUB_TOKEN` in the environment, the lookups at `api.github.com` send it, for the higher rate limit. A redirect to another host gets no token, and a refused token names the variable.
- Ctrl+C stops a download within a second.
- `switch -Verbose` and `upgrade system -Verbose` give `--verbose` to `chezmoi apply` and `--verbose-logs` to `winget configure`.
- `upgrade system` prints the findings of the environment checks of `checkhealth` after a complete run, such as a second copy of a command on PATH. Its exit status stays.
- `checkhealth` has a `wsl` line when an enabled package needs WSL 2, such as `RedHat.Podman`. It warns about a WSL that is not ready, with the command that fixes it.
- Tab completes the command of the `vitra` function of the core profile. The names come from `vitra help`.
- The last line of `plan` counts the changes, the unchanged resources and the conflicts, such as `Plan: 3 changes, 41 unchanged.` It replaces `Plan changes nothing.`
- `plan -Verbose` also lists each resource without a change, with `=`.
- A failed command prints one line, `vitra:` and its message, to the error stream. It printed the error view of PowerShell, with the source line of the core. With `-Verbose`, the script stack follows.
- A failed `install.ps1` prints one line, `install:` and its message, and exits with 1. Windows PowerShell printed the whole script with the error.
- In a host without a console, such as the ISE or a remote session, the message of a failed command goes to the error line of the host. It showed nothing.
- A line has a color only on a terminal. `NO_COLOR`, `CI` and `TERM=dumb` turn the colors off. The markers and the words stay.

## [0.5.0] - 2026-12-30

The machine wrapper `nacre.ps1` stays the same.

### Changed

- The Herdr prefix is `ctrl+space`, and the keys follow orbit.nvim. `q` closes a pane, `shift+q` detaches, `n` opens a tab, and `tab` selects the next tab. Press the prefix and then `space` to see all keys.

## [0.4.0] - 2026-12-28

The machine wrapper `nacre.ps1` stays the same.

### Changed

- **Breaking:** a command stops at `-Yes`, `-Rev` or `-Version` when it does not use that option. It ignored them. `plan` still accepts `-Yes`, for the wrappers before 0.2.0.
- The operation guide says what an upgrade of PowerShell from inside `pwsh` does, from a trial on Windows Server 2025.

### Fixed

- `switch`, `upgrade system`, `rollback` and `uninstall -Yes` wait for a run that already works on the host. Without a managed module, two runs could take the same generation number. `uninstall` could delete the files of a running switch.
- A crash during a write no longer leaves an incomplete record of a switch, a generation or a package change.

## [0.3.0] - 2026-12-28

The machine wrapper `nacre.ps1` stays the same.

### Added

- `generations` lists the completed switches. The last switch of an older version is generation 1.
- `rollback` applies the artifact of an earlier generation again. It deletes no home file and downgrades no package without a declared `Version`.
- `changes` shows the packages that the last package run installed, upgraded or removed, or those of each run since a time.
- `uninstall` shows what it deletes and what stays. With `-Yes`, it deletes the state of nacre-windows and keeps the packages and the home files.
- The operation guide tells you how to upgrade PowerShell, to return to an earlier state and to stop managing a host.

### Changed

- `status` shows the number of the newest generation.
- A package run that changes a package needs about 9 s more, to record the versions.

### Fixed

- `switch` stops before the first change when `XDG_CONFIG_HOME` has another value. It left the marker of an interrupted switch.

## [0.2.0] - 2026-12-23

Copy `templates/machine/nacre.ps1` into the machine repository. An old wrapper runs the new core, but it has no `-Json` and does not work from Git Bash.

### Added

- The `minimal` role supplies the Herdr workflow for separate services in each Git worktree: Herdr, Python, Process Compose, the `pcw` command, the herdr-compose plugin and a Herdr configuration.
- `Tools` declares programs from GitHub release archives. `lock` pins the release and the checksum of its asset, and `switch` puts the program in `~/.local/bin`.
- `HerdrPlugin` on a source links its directory as a Herdr plugin. A plugin that you disabled stays disabled.
- The `minimal` role has the command-line tools of nacre: bat, btop, chafa, fastfetch, gum, jq, lazygit, lsd, 7-Zip, pnpm, tldr, wget and yt-dlp. The profile defines `l`, `la`, `ll` and `lt` with lsd.
- The `workstation` role has the desktop programs of nacre: Zen Browser, Vesktop, Vicinae, Sunshine, mpv, ImageMagick, cava, Claude Desktop, Claude Code, Codex, Tailscale and Podman. Sunshine and Tailscale install a service.
- `docs/reference/` has the settings, packages and commands, generated from the code.
- `status` prints the checkout, the core, the last switch and pending work.
- `packages` lists each declared package with its owner, state and version, and each package that no layer declares. `-Json` prints one JSON object.

### Changed

- **Breaking:** `doctor` is now `checkhealth`, as in nacre. It prints an `ok` line for each healthy check and a `note` or `warn` line for each finding, and exits 1 after a `warn`.
- **Breaking:** the setting `Doctor` is now `Checkhealth`.
- `help` prints the same English text on each host.
- `switch` and `upgrade system` ask WinGet first which packages are missing, wrongly pinned or outdated, and configure only those. A run without such a package needs seconds, not minutes.
- `switch` and `upgrade system` name each stage, list each package change before it starts, and show its number while WinGet works. They say that an installer can wait for an elevation prompt.
- `switch` adds `~/.local/bin` to the User PATH while a tool or a home file is in that directory. `plan` announces it, and `checkhealth` reports a missing entry.

### Fixed

- `nacre` and `install.ps1` work from Git Bash, which puts another `tar` first on PATH.
- A WinGet query that fails one time, such as while another `nacre` command runs, runs again.
- `help` no longer shows a source comment below the last example.

## [0.1.5] - 2026-12-22

### Changed

- When `winget configure` fails, `switch` also shows the hexadecimal code, such as `0x80004005`, and tells you how to find the WinGet logs.
- The help and the operation guide state that `-Yes` acts only in `switch`, `upgrade system` and `upgrade self`. Other commands ignore it, as before.
- The README states the license as GPL-3.0-or-later.

### Fixed

- `help` shows the help text of the commands. It printed only the syntax.

## [0.1.4] - 2026-11-25

### Fixed

- `plan` and `doctor` confirm each package that `winget export` leaves out with `winget list`, so installed packages that export does not match, such as Node.js LTS or WezTerm, are no longer reported as missing.

## [0.1.3] - 2026-11-25

### Fixed

- `plan` and `doctor` no longer report an installed package as missing when its source no longer offers the installed version, such as an older Node.js LTS.
- The wrapper, the core and `install.ps1` hide PowerShell's own progress bars, which left broken lines behind.

## [0.1.2] - 2026-11-25

### Changed

- `plan` and `doctor` compare the declared packages with one `winget export` instead of a WinGet DSC test per package, which is much faster. They no longer ask for the configuration agreement.
- `install.ps1` runs the release wrapper in its own process, as the `nacre` function does, so WinGet draws its progress bar correctly. A process that blocks script files still uses a `RemoteSigned` child process.

## [0.1.1] - 2026-11-25

### Fixed

- `upgrade self` and `install.ps1` keep WinGet on the console, so its progress bar, colors and non-ASCII text show correctly.
- A declined WinGet configuration agreement ends `switch` with a one-line note and leaves no pending marker.

## [0.1.0] - 2026-11-24

### Added

- `install.ps1`, a release asset: `irm https://github.com/abnertu/nacre-windows/releases/latest/download/install.ps1 | iex` sets up a machine repository or upgrades the existing one.
- `upgrade self` pins the newest core on the lock's channel (`Core.Ref`, or the newest release), then plans, asks and switches.
- The core PowerShell profile defines `nacre`, which runs the machine wrapper from any directory.
- Each cached core is verified against its pin through recorded archive and tree hashes.

### Changed

- `update` is now `upgrade system`.
- Home files live in `files/home/` (core) and `files/` (machine) under their target names. Build derives the chezmoi source names.

### Removed

- `lock core`; run `upgrade self`.

[Unreleased]: https://github.com/abnertu/vitra/compare/0.5.0...HEAD
[0.5.0]: https://github.com/abnertu/nacre-windows/compare/0.4.0...0.5.0
[0.4.0]: https://github.com/abnertu/nacre-windows/compare/0.3.0...0.4.0
[0.3.0]: https://github.com/abnertu/nacre-windows/compare/0.2.0...0.3.0
[0.2.0]: https://github.com/abnertu/nacre-windows/compare/0.1.5...0.2.0
[0.1.5]: https://github.com/abnertu/nacre-windows/compare/0.1.4...0.1.5
[0.1.4]: https://github.com/abnertu/nacre-windows/compare/0.1.3...0.1.4
[0.1.3]: https://github.com/abnertu/nacre-windows/compare/0.1.2...0.1.3
[0.1.2]: https://github.com/abnertu/nacre-windows/compare/0.1.1...0.1.2
[0.1.1]: https://github.com/abnertu/nacre-windows/compare/0.1.0...0.1.1
[0.1.0]: https://github.com/abnertu/nacre-windows/releases/tag/0.1.0
