# CLI reference

Generated from `vitra help` by `scripts/docs.ps1`. Do not edit it.

```text
usage: vitra <command> [arguments] [-OverrideCore <path>]

Deployment
  plan                   show what switch would change; changes nothing
                         + adds, ~ changes, ! stops switch, - is a note
                         exits 1 when a line starts with !
                         -Verbose adds the diff of each home file, which
                         can show a secret that a file on this host holds
  switch [-Yes]          apply packages, then modules, then home files
                         installs each missing package, upgrades none
  upgrade system [-Yes]  switch, and upgrade each package without Version or Hold
  upgrade self [-Yes]    pin the newest core on the lock's channel, plan, then switch
                         -Ref <name> follows a branch, or pins a tag; default main
                         -Rev <commit> pins one commit and keeps the channel
  lock [<name>...]       pin sources, tools and modules, by default each enabled one
                         -Rev <ref> pins a source to a commit or a tool to a release tag
                         -Version <version> pins a module to a Gallery version
  rollback [<n>] [-Yes]  switch to generation n, by default the one before the newest
                         downgrades no package without Version
  uninstall [-Yes]       stop managing this host; keeps packages and home files
                         without -Yes, only show what goes and what stays

Inspection
  status                 checkout, core, last switch and pending work
  checkhealth            report problems that need attention; changes nothing
                         exits 1 when a line starts with warn
  packages [-Json]       list declared and unmanaged packages; changes nothing
                         -Json prints the list as one JSON object
  changes [<time>]       package changes of the last run that made one, or since a time
  generations            list the completed switches; * marks the newest

Source
  build                  evaluate the machine and print the artifact path
  version                print the core version
  help                   print this text

-Yes accepts the WinGet configuration agreement and applies home files
without a prompt. It first copies each home file that it replaces and
that Vitra did not write, to the originals directory of the state.
In upgrade self, it switches without a question.
In uninstall, it deletes the state of Vitra.
A command stops at an option that it does not use.
-Verbose makes plan, switch and upgrade print the artifact path. A failure
of these commands prints it too. In plan, -Verbose also lists each
resource without a change, with =. In switch and upgrade system, it
reaches chezmoi, which then prints the diff of each home file, and
WinGet, which then writes more to its log files.
A failed command prints one line, vitra: and the message, to the error
stream, and exits with 1. With -Verbose, the script stack follows.
A line has a color only on a terminal. NO_COLOR, CI and TERM=dumb turn
the colors off.
-OverrideCore runs a local core checkout instead of the pinned core.

The vitra function of the core profile runs the machine's vitra.ps1 from
any directory. The checkout is VITRA_DIR, else ~/.config/vitra.
```
