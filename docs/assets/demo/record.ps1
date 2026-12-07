#Requires -Version 7.0
<#
.SYNOPSIS
    Record the demo GIF on a GitHub-hosted Windows runner.
.DESCRIPTION
    The hidden setup makes a machine repository from templates/machine, pins
    the core at -Rev and commits the lock. VHS then records each scene tape,
    and ffmpeg joins the scene GIFs. The gates accept demo.gif or rename it
    to rejected.gif.

    This script installs packages and writes home files. So it runs only in
    GitHub Actions, where the host is disposable.
.EXAMPLE
    pwsh -NoProfile -File docs/assets/demo/record.ps1 -Rev $env:GITHUB_SHA -Account $env:GITHUB_REPOSITORY_OWNER -Out out
#>
[CmdletBinding()]
param(
    # The pushed core commit that the demo machine pins.
    [Parameter(Mandatory = $true)]
    [string]$Rev,

    # The maintainer account. No recorded text may name it.
    [Parameter(Mandatory = $true)]
    [string]$Account,

    [Parameter(Mandatory = $true)]
    [string]$Out
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if ($env:GITHUB_ACTIONS -ne 'true') {
    throw 'Run the recorder only through the Record Demo workflow. It installs packages and writes home files.'
}

$demo = $PSScriptRoot
$core = (Resolve-Path -LiteralPath (Join-Path $demo '..\..\..')).Path
$entry = 'Type `Set-Location $env:NW_DEMO_MACHINE; . $env:NW_DEMO_SESSION`'
$packages = [ordered]@{ 'Casey.Just' = 'just'; 'sharkdp.fd' = 'fd'; 'twpayne.chezmoi' = 'chezmoi' }
$homeFiles = @('.config\git\config', '.config\powershell\profile.ps1')
$budget = @{ Width = 1200; Height = 600; Seconds = 40; Bytes = 2000000 }

# The story: each scene tape, its typed commands and the lines that the
# transcript must hold for each command. Each command must end with status 0.
$missing = @($packages.Keys | ForEach-Object { "+ package $_ (missing; switch installs it)" })

$story = @(
    @{
        Tape  = 'scene-1.tape'
        Beats = @(
            @{
                Command = '.\nacre.ps1 plan'
                Shows   = $missing + @('Switch sets User XDG_CONFIG_HOME to', 'chezmoi is not installed yet', 'Plan changes nothing.')
                Lacks   = @()
            }
        )
    }
    @{
        Tape  = 'scene-2.tape'
        Beats = @(
            @{
                Command = '.\nacre.ps1 switch -Yes'
                Shows   = @('Set User XDG_CONFIG_HOME to', 'Switched to ')
                Lacks   = @()
            }
        )
    }
    @{
        Tape  = 'scene-3.tape'
        Beats = @(
            @{
                Command = '.\nacre.ps1 plan'
                Shows   = @('Packages: each declared package is installed.', 'Plan changes nothing.')
                Lacks   = @('+ package', 'XDG_CONFIG_HOME', 'chezmoi is not installed yet')
            }
            @{
                Command = 'Get-Content ~\.config\git\config -Head 2'
                Shows   = @('# nacre-windows Git baseline.')
                Lacks   = @()
            }
        )
    }
)

$beats = @($story | ForEach-Object { $_.Beats })
$failures = @()

function Invoke-Git {
    param([string]$Directory, [string[]]$Arguments)
    & git -C $Directory -c user.name=demo -c user.email=demo@example.invalid @Arguments
    if ($LASTEXITCODE -ne 0) { throw "git $($Arguments -join ' ') failed with exit code $LASTEXITCODE." }
}

# Add the persistent PATH entries that this process does not have yet.
function Update-ProcessPath {
    $current = @($env:Path -split ';' | Where-Object { $_ })

    foreach ($scope in @('Machine', 'User')) {
        foreach ($item in @([Environment]::GetEnvironmentVariable('Path', $scope) -split ';')) {
            $expanded = [Environment]::ExpandEnvironmentVariables($item.Trim())
            if ($expanded -and $current -notcontains $expanded) { $current += $expanded }
        }
    }

    $env:Path = $current -join ';'
}

# Return the commands that a tape types on camera. Reject a tape whose
# first typed line is not the hidden line that enters the session.
function Get-TypedCommand {
    param([string]$Path)
    $visible = $false
    $entered = $false
    $commands = @()

    foreach ($line in [IO.File]::ReadAllLines($Path)) {
        if ($line -eq 'Hide') {
            $visible = $false
        } elseif ($line -eq 'Show') {
            $visible = $true
        } elseif ($line -eq $entry -and -not $visible -and -not $entered) {
            $entered = $true
        } elseif ($line.StartsWith('Type ') -and -not $entered) {
            throw "$(Split-Path -Leaf $Path) types a line before it enters the session."
        } elseif ($visible -and $line.StartsWith('Type ')) {
            if ($line -notmatch '^Type "(.*)"$') { throw "$(Split-Path -Leaf $Path) has a typed line that the story cannot read: $line" }
            $commands += $Matches[1]
        }
    }

    if (-not $entered) { throw "$(Split-Path -Leaf $Path) never enters the session." }
    return $commands
}

# Return the output lines of each command in the transcript, in order.
function Get-TranscriptOutput {
    param([string]$Text)
    $outputs = @()

    foreach ($line in ($Text -split "`r?`n")) {
        if ($line.StartsWith('PS>')) {
            $outputs += @{ Command = $line.Substring(3); Lines = @() }
        } elseif ($outputs.Count -gt 0) {
            $outputs[-1].Lines += $line
        }
    }

    return @($outputs | Where-Object { $_.Command -ne 'Stop-NwDemoSession' })
}

# Tape gate, before any change to the host.
$tapes = @(Get-ChildItem -LiteralPath $demo -Filter 'scene-*.tape' | Sort-Object Name)

$tapeNames = @($tapes | ForEach-Object { $_.Name })

if (($tapeNames -join ' ') -ne (@($story | ForEach-Object { $_.Tape }) -join ' ')) {
    throw "The tapes '$($tapeNames -join ' ')' differ from the story."
}

foreach ($scene in $story) {
    $typed = @(Get-TypedCommand (Join-Path $demo $scene.Tape))

    if (($typed -join "`n") -ne (@($scene.Beats | ForEach-Object { $_.Command }) -join "`n")) {
        throw "$($scene.Tape) types other commands than its story."
    }
}

$work = Join-Path ([IO.Path]::GetTempPath()) ('nw-demo-' + [guid]::NewGuid().ToString('N'))
$machine = Join-Path $work 'machine'
New-Item -ItemType Directory -Force -Path $machine, $Out | Out-Null
$Out = (Resolve-Path -LiteralPath $Out).Path
$transcriptPath = Join-Path $Out 'transcript.txt'
$statusPath = Join-Path $Out 'status.tsv'
$gif = Join-Path $Out 'demo.gif'

# Hidden setup: the minimal role, withdrawn down to three small packages.
Copy-Item -Path (Join-Path $core 'templates\machine\*') -Destination $machine -Recurse -Force

$declaration = @'
# Demo machine: the minimal role, withdrawn down to three small packages.
@{
    SchemaVersion = 1
    Role          = 'minimal'

    Packages      = @{
        'Git.Git'                     = $false
        'Microsoft.PowerShell'        = $false
        'GitHub.cli'                  = $false
        'Neovim.Neovim'               = $false
        'tree-sitter.tree-sitter-cli' = $false
        'DEVCOM.Lua'                  = $false
        'OpenJS.NodeJS.LTS'           = $false
        'Starship.Starship'           = $false
        'BurntSushi.ripgrep.MSVC'     = $false
        'junegunn.fzf'                = $false
    }

    Sources       = @{ Neovim = $false }
    Modules       = @{ PSReadLine = $false }
}
'@

[IO.File]::WriteAllText((Join-Path $machine 'machine.psd1'), $declaration.Replace("`r`n", "`n") + "`n")
Invoke-Git $machine @('init', '-q', '-b', 'main')
Invoke-Git $machine @('add', '-A')
Invoke-Git $machine @('commit', '-q', '-m', 'feat: declare the demo machine')
Push-Location $machine

try {
    # Without a console, upgrade self pins the core and stops after the plan.
    & pwsh -NoProfile -NonInteractive -File .\nacre.ps1 upgrade self -Rev $Rev *>&1 | Tee-Object -FilePath (Join-Path $Out 'setup.log')
    if ($LASTEXITCODE -ne 0) { throw "upgrade self failed with exit code $LASTEXITCODE." }
} finally {
    Pop-Location
}

Invoke-Git $machine @('add', '-A')
Invoke-Git $machine @('commit', '-q', '-m', 'build: pin the core')
$dirty = @(& git -C $machine status --porcelain)
if ($dirty.Count -gt 0) { throw "The machine repository is not clean: $($dirty -join '; ')" }

$env:NW_DEMO_SESSION = Join-Path $demo 'session.ps1'
$env:NW_DEMO_MACHINE = $machine
$env:NW_DEMO_TRANSCRIPT = $transcriptPath
$env:NW_DEMO_STATUS = $statusPath

# VHS resolves each Output line from the current directory, so the outputs
# stay out of the machine repository.
Push-Location $Out

try {
    foreach ($tape in $tapes) {
        # Each scene is a new shell. Give it the persistent PATH, as a new terminal has.
        Update-ProcessPath
        & vhs $tape.FullName *>&1 | Add-Content -LiteralPath (Join-Path $Out 'vhs.log')
        if ($LASTEXITCODE -ne 0) { $failures += "vhs $($tape.Name) exited with $LASTEXITCODE." }
        $dirty = @(& git -C $machine status --porcelain)
        if ($dirty.Count -gt 0) { $failures += "The machine repository is dirty after $($tape.Name): $($dirty -join '; ')" }
    }

    # VHS makes each scene GIF from exact frames. A join of video scenes is
    # more than three times larger.
    $scenes = @($tapes | ForEach-Object { "$($_.BaseName).gif" })
    $inputs = @($scenes | ForEach-Object { '-i'; $_ })
    $streams = (0..($scenes.Count - 1) | ForEach-Object { "[$_`:v]" }) -join ''
    $filter = "${streams}concat=n=$($scenes.Count):v=1,split[a][b];[a]palettegen=stats_mode=diff[p];[b][p]paletteuse=dither=none:diff_mode=rectangle"
    & ffmpeg -v error -y @inputs -filter_complex $filter demo.gif
    if ($LASTEXITCODE -ne 0) { $failures += "The ffmpeg join exited with $LASTEXITCODE." }
} finally {
    Pop-Location
}

# Status gate: the typed commands of the story, each with status 0.
$statuses = @()
if (Test-Path -LiteralPath $statusPath) { $statuses = @(Get-Content -LiteralPath $statusPath) }
$expected = @($beats | ForEach-Object { "$($_.Command)`t0" })

if (($statuses -join "`n") -ne ($expected -join "`n")) {
    $failures += "Status gate: recorded '$($statuses -join ' | ')'."
}

# Story gate: the transcript holds each command with its expected lines.
$transcript = ''
if (Test-Path -LiteralPath $transcriptPath) { $transcript = [IO.File]::ReadAllText($transcriptPath) }
$outputs = @(Get-TranscriptOutput $transcript)
$ran = @($outputs | ForEach-Object { $_.Command })

if (($ran -join "`n") -ne (@($beats | ForEach-Object { $_.Command }) -join "`n")) {
    $failures += "Story gate: the transcript holds the commands '$($ran -join ' | ')'."
} else {
    for ($index = 0; $index -lt $beats.Count; $index++) {
        $beat = $beats[$index]
        $text = $outputs[$index].Lines -join "`n"

        foreach ($line in $beat.Shows) {
            if (-not $text.Contains($line)) { $failures += "Story gate: '$($beat.Command)' does not show '$line'." }
        }

        foreach ($line in $beat.Lacks) {
            if ($text.Contains($line)) { $failures += "Story gate: '$($beat.Command)' shows '$line'." }
        }
    }
}

# Identifier gate: the transcript and the screen text of each scene name no
# maintainer account, no dirty revision and no email address.
$name = [regex]::Escape($Account)

$patterns = @(
    '-dirty'
    "/home/$name\b"
    "C:\\Users\\$name\b"
    "\b$name@"
    '\b(?!git@)[\w.+-]+@[\w-]+(?:\.[\w-]+)*\.[A-Za-z]{2,}\b'
)

$screens = @(Get-ChildItem -LiteralPath $Out -Filter 'scene-*.ascii' | Sort-Object Name)
if ($screens.Count -ne $tapes.Count) { $failures += "Identifier gate: $($screens.Count) screen text files for $($tapes.Count) tapes." }
$recorded = $transcript + "`n" + (@($screens | ForEach-Object { [IO.File]::ReadAllText($_.FullName) }) -join "`n")

foreach ($pattern in $patterns) {
    foreach ($match in [regex]::Matches($recorded, $pattern, 'IgnoreCase')) {
        $failures += "Identifier gate: the recording holds '$($match.Value)'."
    }
}

# Proof outside the recording: read the host state that the switch declares.
$verify = @("commit $Rev")
Update-ProcessPath

foreach ($id in $packages.Keys) {
    $command = Get-Command -Name $packages[$id] -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1

    if ($command) {
        $verify += "command $($packages[$id]): $(@(& $command.Source --version)[0])"
    } else {
        $failures += "Host state: $($packages[$id]) is not on the persistent PATH."
    }

    & winget list --id $id --exact --source winget --accept-source-agreements --disable-interactivity *> $null
    $verify += "winget list $id`: exit $LASTEXITCODE"
    if ($LASTEXITCODE -ne 0) { $failures += "Host state: winget does not list $id." }
}

foreach ($file in $homeFiles) {
    $present = Test-Path -LiteralPath (Join-Path $HOME $file)
    $verify += "home file $file`: $present"
    if (-not $present) { $failures += "Host state: the home file $file is absent." }
}

$state = Join-Path $env:LOCALAPPDATA 'nacre-windows'
$current = Test-Path -LiteralPath (Join-Path $state 'current.json')
$pending = Test-Path -LiteralPath (Join-Path $state 'pending.json')
$verify += "current.json: $current"
$verify += "pending.json: $pending"
if (-not $current -or $pending) { $failures += 'Host state: the switch left no current receipt, or it left a pending one.' }

# Budget gate.
if (Test-Path -LiteralPath $gif) {
    $probe = @(& ffprobe -v error -show_entries 'stream=width,height:format=duration,size' -of 'default=nw=1' $gif)
    $media = @{}
    foreach ($line in $probe) { $media[($line -split '=')[0]] = ($line -split '=')[1] }
    $verify += "demo.gif: $($probe -join ' ')"

    if ([int]$media.width -ne $budget.Width -or [int]$media.height -ne $budget.Height) {
        $failures += "Budget gate: demo.gif is $($media.width)x$($media.height)."
    }

    if ([double]$media.duration -gt $budget.Seconds) { $failures += "Budget gate: demo.gif plays for $($media.duration) s." }
    if ([long]$media.size -gt $budget.Bytes) { $failures += "Budget gate: demo.gif has $($media.size) bytes." }
} else {
    $failures += 'No demo.gif.'
}

$verify += "vhs: $(@(& vhs --version)[0])"
$verify += "ffmpeg: $(@(& ffmpeg -version)[0])"
[IO.File]::WriteAllLines((Join-Path $Out 'verify.txt'), [string[]]($verify + @($failures | ForEach-Object { "REJECTED: $_" })))
Get-Content -LiteralPath (Join-Path $Out 'verify.txt')

if ($failures.Count -gt 0) {
    if (Test-Path -LiteralPath $gif) { Move-Item -LiteralPath $gif -Destination (Join-Path $Out 'rejected.gif') -Force }
    exit 1
}
