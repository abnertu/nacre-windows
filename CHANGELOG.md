# Changelog

All notable changes to this project are documented in this file.
The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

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

[Unreleased]: https://github.com/abnertu/nacre-windows/compare/0.2.0...HEAD
[0.2.0]: https://github.com/abnertu/nacre-windows/compare/0.1.5...0.2.0
[0.1.5]: https://github.com/abnertu/nacre-windows/compare/0.1.4...0.1.5
[0.1.4]: https://github.com/abnertu/nacre-windows/compare/0.1.3...0.1.4
[0.1.3]: https://github.com/abnertu/nacre-windows/compare/0.1.2...0.1.3
[0.1.2]: https://github.com/abnertu/nacre-windows/compare/0.1.1...0.1.2
[0.1.1]: https://github.com/abnertu/nacre-windows/compare/0.1.0...0.1.1
[0.1.0]: https://github.com/abnertu/nacre-windows/releases/tag/0.1.0
