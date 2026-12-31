<#
.SYNOPSIS
    Record the demo GIF in Windows Sandbox.
.DESCRIPTION
    The hidden setup sets the WinGet logging level and downloader. It makes a
    machine repository from templates/machine, pins the core at -Rev and
    commits the lock. Then bootstrap.ps1 initializes the WinGet DSC
    processor, with a time limit and one retry. VHS records each scene tape,
    and ffmpeg joins the scene GIFs.

    collect-logs.ps1 then copies the WinGet logs and exports the event logs,
    also when the recorder stops. The gates accept demo.gif or rename it to
    rejected.gif. verify.txt names each note and each reason for a rejection.
    accepted.json holds the commit and the checksum of an accepted demo.gif.

    This script installs packages and writes home files. So it runs only in
    Windows Sandbox, where record-in-sandbox.ps1 starts it.
#>
# Get-Help reads no help block that follows a #Requires line.
#Requires -Version 7.0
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

& (Join-Path $PSScriptRoot 'assert-sandbox.ps1')

$demo = $PSScriptRoot
$core = (Resolve-Path -LiteralPath (Join-Path $demo '..\..\..')).Path
$entry = 'Type `Set-Location $env:VITRA_DEMO_MACHINE; . $env:VITRA_DEMO_SESSION`'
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
                Command = '.\vitra.ps1 plan'
                Shows   = $missing + @('Switch sets User XDG_CONFIG_HOME to', 'chezmoi is not installed yet', 'Plan changes nothing.')
                Lacks   = @()
            }
        )
    }
    @{
        Tape  = 'scene-2.tape'
        Beats = @(
            @{
                Command = '.\vitra.ps1 switch -Yes'
                Shows   = @('Set User XDG_CONFIG_HOME to', '3 of 3 packages need a change:', '3/3 install twpayne.chezmoi', 'Switched to ')
                Lacks   = @()
            }
        )
    }
    @{
        Tape  = 'scene-3.tape'
        Beats = @(
            @{
                Command = '.\vitra.ps1 plan'
                Shows   = @('Packages: each declared package is installed.', 'Plan changes nothing.')
                Lacks   = @('+ package', 'XDG_CONFIG_HOME', 'chezmoi is not installed yet')
            }
            @{
                Command = 'Get-Content ~\.config\git\config -Head 2'
                Shows   = @('# Vitra Git baseline.')
                Lacks   = @()
            }
        )
    }
)

$beats = @($story | ForEach-Object { $_.Beats })
$failures = @()
# A note goes to verify.txt and does not reject the recording.
$notes = @()
$verify = @("commit $Rev")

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

# Make each later WinGet call, the recorded switch included, log at the
# verbose level and download without Delivery Optimization, which needs 20 s
# and more for a small file in Sandbox. A command-line flag would change the
# product call.
function Set-WinGetSettings {
    $export = (@(& winget settings export) -join "`n")
    if ($LASTEXITCODE -ne 0) { throw "winget settings export failed with exit code $LASTEXITCODE." }
    $path = [Environment]::ExpandEnvironmentVariables(($export | ConvertFrom-Json).userSettingsFile)
    $settings = @{}

    if (Test-Path -LiteralPath $path) {
        $text = [IO.File]::ReadAllText($path)
        if ($text.Trim()) { $settings = $text | ConvertFrom-Json -AsHashtable }
    }

    if ($settings['logging'] -isnot [Collections.IDictionary]) { $settings['logging'] = @{} }
    if ($settings['network'] -isnot [Collections.IDictionary]) { $settings['network'] = @{} }
    $settings['logging']['level'] = 'verbose'
    $settings['network']['downloader'] = 'wininet'
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $path) | Out-Null
    [IO.File]::WriteAllText($path, ($settings | ConvertTo-Json -Depth 20))
}

function Write-Verify {
    $lines = $verify + @($notes | ForEach-Object { "NOTE: $_" }) + @($failures | ForEach-Object { "REJECTED: $_" })
    [IO.File]::WriteAllLines((Join-Path $Out 'verify.txt'), [string[]]$lines)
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

    return @($outputs | Where-Object { $_.Command -ne 'Stop-VitraDemoSession' })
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

$work = Join-Path ([IO.Path]::GetTempPath()) ('vitra-demo-' + [guid]::NewGuid().ToString('N'))
$machine = Join-Path $work 'machine'
New-Item -ItemType Directory -Force -Path $machine, $Out | Out-Null
$Out = (Resolve-Path -LiteralPath $Out).Path
$transcriptPath = Join-Path $Out 'transcript.txt'
$statusPath = Join-Path $Out 'status.tsv'
$bootstrapPath = Join-Path $Out 'bootstrap.log'
$gif = Join-Path $Out 'demo.gif'
$stopped = $false

# collect-logs.ps1 copies each WinGet log since this time.
$start = Get-Date

try {
    Set-WinGetSettings

    # Hidden setup: the minimal role, withdrawn down to the packages of the
    # story, so that a new package of the role stays out of the recording.
    Copy-Item -Path (Join-Path $core 'templates\machine\*') -Destination $machine -Recurse -Force
    $role = Import-PowerShellDataFile -LiteralPath (Join-Path $core 'roles\minimal.psd1')
    $kept = @($packages.Keys)
    $lines = @('# Demo machine: the minimal role, withdrawn down to three small packages.', '@{', '    SchemaVersion = 1', "    Role = 'minimal'")

    foreach ($section in 'Packages', 'Sources', 'Tools', 'Modules') {
        $names = @($role[$section].Keys | Where-Object { $kept -notcontains $_ } | Sort-Object)
        $lines += @("    $section = @{") + @($names | ForEach-Object { "        '$_' = `$false" }) + '    }'
    }

    # The Herdr files. The other core files are part of the story.
    $lines += @('    Files = @{') + @('.config/herdr/config.toml', '.local/bin/pcw', '.local/bin/pcw.cmd' | ForEach-Object { "        '$_' = `$false" }) + @('    }', '}')
    $declaration = $lines -join "`n"

    [IO.File]::WriteAllText((Join-Path $machine 'machine.psd1'), $declaration + "`n")
    Invoke-Git $machine @('init', '-q', '-b', 'main')
    Invoke-Git $machine @('add', '-A')
    Invoke-Git $machine @('commit', '-q', '-m', 'feat: declare the demo machine')
    Push-Location $machine

    try {
        # Without a console, upgrade self pins the core and stops after the plan.
        & pwsh -NoProfile -NonInteractive -File .\vitra.ps1 upgrade self -Rev $Rev *>&1 | Tee-Object -FilePath (Join-Path $Out 'setup.log')
        if ($LASTEXITCODE -ne 0) { throw "upgrade self failed with exit code $LASTEXITCODE." }
        Invoke-Git $machine @('add', '-A')
        Invoke-Git $machine @('commit', '-q', '-m', 'build: pin the core')
        $built = @(& pwsh -NoProfile -NonInteractive -File .\vitra.ps1 build | Where-Object { $_ })
        if ($LASTEXITCODE -ne 0) { throw "build failed with exit code $LASTEXITCODE." }
        if ($built.Count -eq 0) { throw 'build printed no artifact path.' }
        $artifact = $built[-1]
    } finally {
        Pop-Location
    }

    # The first initialization of the WinGet DSC processor is slow and can
    # fail. It runs here, off camera, where it can retry and log.
    & pwsh -NoProfile -NonInteractive -File (Join-Path $demo 'bootstrap.ps1') -Document (Join-Path $artifact 'configuration.winget') -Log $bootstrapPath
    $bootstrap = $LASTEXITCODE
    $lines = @(Get-Content -LiteralPath $bootstrapPath -ErrorAction SilentlyContinue)
    $first = @($lines | Where-Object { $_.StartsWith('attempt 1: ') })
    if ($first.Count -gt 0 -and -not $first[0].Contains(': exit 0 after ')) { $notes += "Bootstrap: $($first[0])." }

    if ($bootstrap -ne 0) {
        # The last line of bootstrap.log names the outcome.
        $reason = @($lines | Where-Object { $_.StartsWith('result: ') } | Select-Object -Last 1)
        if ($reason.Count -eq 0) { $reason = @("bootstrap.ps1 wrote no result line") }
        $failures += "Bootstrap: exit $bootstrap, $($reason[0]). See bootstrap.log."
        throw 'The WinGet DSC bootstrap failed.'
    }

    $dirty = @(& git -C $machine status --porcelain)
    if ($dirty.Count -gt 0) { throw "The machine repository is not clean: $($dirty -join '; ')" }

    $env:VITRA_DEMO_SESSION = Join-Path $demo 'session.ps1'
    $env:VITRA_DEMO_MACHINE = $machine
    $env:VITRA_DEMO_TRANSCRIPT = $transcriptPath
    $env:VITRA_DEMO_STATUS = $statusPath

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
        # more than three times larger. stats_mode=full keeps the colors of lines
        # that do not change.
        $scenes = @($tapes | ForEach-Object { "$($_.BaseName).gif" })
        $inputs = @($scenes | ForEach-Object { '-i'; $_ })
        $streams = (0..($scenes.Count - 1) | ForEach-Object { "[$_`:v]" }) -join ''
        $filter = "${streams}concat=n=$($scenes.Count):v=1,split[a][b];[a]palettegen=max_colors=256:stats_mode=full[p];[b][p]paletteuse=dither=none:diff_mode=rectangle"
        & ffmpeg -v error -y @inputs -filter_complex $filter demo.gif
        if ($LASTEXITCODE -ne 0) { $failures += "The ffmpeg join exited with $LASTEXITCODE." }
    } finally {
        Pop-Location
    }

    # Proof outside the recording: read the host state that the switch declares.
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

    $state = Join-Path $env:LOCALAPPDATA 'vitra'
    $current = Test-Path -LiteralPath (Join-Path $state 'current.json')
    $pending = Test-Path -LiteralPath (Join-Path $state 'pending.json')
    $verify += "current.json: $current"
    $verify += "pending.json: $pending"
    if (-not $current -or $pending) { $failures += 'Host state: the switch left no current receipt, or it left a pending one.' }
} catch {
    $stopped = $true
    $failures += "Stopped: $($_.Exception.Message)"
} finally {
    # A stopped recorder also leaves the logs and the reason in the output directory.
    try {
        & (Join-Path $demo 'collect-logs.ps1') -Since $start -Out $Out
    } catch {
        $failures += "Log collection: $($_.Exception.Message)"
    }

    Write-Verify
}

if ($stopped) {
    Get-Content -LiteralPath (Join-Path $Out 'verify.txt')
    if (Test-Path -LiteralPath $gif) { Move-Item -LiteralPath $gif -Destination (Join-Path $Out 'rejected.gif') -Force }
    exit 1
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

        # No package outside the story may be missing.
        $plus = @($outputs[$index].Lines | Where-Object { $_.StartsWith('+ package ') })
        $wanted = @($beat.Shows | Where-Object { $_.StartsWith('+ package ') })
        if ($plus.Count -ne $wanted.Count) { $failures += "Story gate: '$($beat.Command)' lists $($plus.Count) missing packages, not $($wanted.Count)." }
    }
}

# Identifier gate: the transcript, the screen text of each scene and the
# WinGet and event logs name no maintainer account, no
# dirty revision and no email address.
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
$logs = @(Get-ChildItem -LiteralPath (Join-Path $Out 'winget-logs'), (Join-Path $Out 'events') -File -ErrorAction SilentlyContinue | Sort-Object FullName)
$read = @($screens) + @(Get-Item -LiteralPath $bootstrapPath -ErrorAction SilentlyContinue) + $logs
$recorded = @(@{ Name = 'transcript.txt'; Text = $transcript })
$recorded += @($read | ForEach-Object { @{ Name = $_.FullName.Substring($Out.Length + 1); Text = [IO.File]::ReadAllText($_.FullName) } })

foreach ($item in $recorded) {
    $found = @(foreach ($pattern in $patterns) {
            [regex]::Matches($item.Text, $pattern, 'IgnoreCase') | ForEach-Object { $_.Value }
        })

    foreach ($value in @($found | Sort-Object -Unique)) {
        $failures += "Identifier gate: $($item.Name) holds '$value'."
    }
}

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
Write-Verify
Get-Content -LiteralPath (Join-Path $Out 'verify.txt')

if ($failures.Count -gt 0) {
    if (Test-Path -LiteralPath $gif) { Move-Item -LiteralPath $gif -Destination (Join-Path $Out 'rejected.gif') -Force }
    exit 1
}

$accepted = @{ Rev = $Rev; Sha256 = (Get-FileHash -LiteralPath $gif).Hash }
[IO.File]::WriteAllText((Join-Path $Out 'accepted.json'), ($accepted | ConvertTo-Json))
