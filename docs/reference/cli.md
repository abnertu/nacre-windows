# CLI reference

Generated from `nacre help` by `scripts/docs.ps1`. Do not edit it.

```text
usage: nacre <command> [arguments] [-OverrideCore <path>]

Deployment
  plan                   show what switch would change; changes nothing
  switch [-Yes]          converge packages, then modules, then home files
                         installs each missing package, upgrades none
  upgrade system [-Yes]  switch, and upgrade each package without Version or Hold
  upgrade self [-Yes]    pin the newest core on the lock's channel, plan, then switch
                         -Ref <branch> follows a branch, -Release the newest release
                         -Rev <commit> pins one commit and keeps the channel
  lock [<name>...]       pin sources, tools and modules, by default each enabled one
                         -Rev <ref> pins a source to a commit or a tool to a release tag
                         -Version <version> pins a module to a Gallery version
  rollback [<n>] [-Yes]  switch to generation n, by default the one before the newest
                         downgrades no package without Version, removes no file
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
without a prompt. In upgrade self, it switches without a question.
In uninstall, it deletes the state of nacre-windows.
A command stops at an option that it does not use.
-OverrideCore runs a local core checkout instead of the pinned core.

The nacre function of the core profile runs the machine's nacre.ps1 from
any directory. The checkout is NACRE_DIR, else ~/.config/nacre.
```
