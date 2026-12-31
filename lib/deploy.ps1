# Plan and switch. Switch converges packages first, then home files.
# The two stages share no rollback transaction.
Set-StrictMode -Version Latest

function Get-VitraChezmoiArguments {
    param([string]$ArtifactPath)
    $state = Get-VitraStateRoot

    return @(
        '--source', (Join-Path $ArtifactPath 'home'),
        '--destination', (Get-VitraHomeRoot),
        '--config', (Join-Path $ArtifactPath 'chezmoi.toml'),
        '--persistent-state', (Join-Path $state 'chezmoistate.boltdb'),
        '--cache', (Join-Path $state 'chezmoi-cache')
    )
}

function Get-VitraConfigHomeState {
    param([System.Collections.IDictionary]$Config)
    $desired = Join-Path (Get-VitraHomeRoot) (($Config['ConfigHome'] -replace '/', '\').Trim('\'))
    # The persistent variable belongs to the real home, not to an alternate one.
    if (Test-VitraAlternateHome) { return @{ Desired = $desired; Effective = $null; State = 'alternate' } }
    $user = [Environment]::GetEnvironmentVariable('XDG_CONFIG_HOME', 'User')
    $machine = [Environment]::GetEnvironmentVariable('XDG_CONFIG_HOME', 'Machine')
    $effective = $machine
    if ($user) { $effective = $user }
    $state = 'missing'

    if ($effective) {
        $state = 'different'
        if ($effective.TrimEnd('\') -ieq $desired.TrimEnd('\')) { $state = 'current' }
    }

    return @{ Desired = $desired; Effective = $effective; State = $state }
}

# Neovim and WezTerm both read XDG_CONFIG_HOME on Windows. Declaring it
# gives every source one config root, as on Linux.
function Set-VitraConfigHome {
    param([System.Collections.IDictionary]$Config)
    $configHome = Get-VitraConfigHomeState $Config

    switch ($configHome.State) {
        'different' {
            throw "XDG_CONFIG_HOME is '$($configHome.Effective)', not '$($configHome.Desired)'. Change ConfigHome or the variable, then switch again."
        }
        'missing' {
            [Environment]::SetEnvironmentVariable('XDG_CONFIG_HOME', $configHome.Desired, 'User')
            Write-VitraLine -Text 'Set' -Style Good -Rest " User XDG_CONFIG_HOME to '$($configHome.Desired)'."
        }
    }

    $env:XDG_CONFIG_HOME = $configHome.Desired
}

# A Development source is a junction from its target to a local worktree.
# State: missing, directory, linked (to the expected path) or other-link.
function Get-VitraTargetState {
    param([string]$Target, [string]$Path)
    $full = Join-Path (Get-VitraHomeRoot) ($Target -replace '/', '\')
    if (-not (Test-Path -LiteralPath $full)) { return @{ Full = $full; State = 'missing'; LinkTarget = $null } }
    $item = Get-Item -LiteralPath $full -Force

    if (-not ($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint)) {
        return @{ Full = $full; State = 'directory'; LinkTarget = $null }
    }

    $linkTarget = [string](@($item.Target)[0])
    $state = 'other-link'
    if ($Path -and $linkTarget.TrimEnd('\') -ieq $Path.TrimEnd('\')) { $state = 'linked' }
    return @{ Full = $full; State = $state; LinkTarget = $linkTarget }
}

# Report each source target that switch cannot converge safely.
function Get-VitraSourceIssues {
    param($Build, [string[]]$WithdrawnLinks = @())
    $issues = @()

    # An archive applied through a junction would replace the worktree,
    # .git included, because the archive owns its directory exactly.
    foreach ($name in (Get-VitraSortedKeys $Build.Archives)) {
        $state = Get-VitraTargetState -Target $Build.Archives[$name]

        if ($state.State -eq 'other-link' -and $WithdrawnLinks -notcontains $state.Full) {
            $issues += "$name`: '$($state.Full)' is a link to '$($state.LinkTarget)'. Remove the link, then switch again."
        }
    }

    foreach ($name in (Get-VitraSortedKeys $Build.Links)) {
        $link = $Build.Links[$name]

        if (-not (Test-Path -LiteralPath $link.Path -PathType Container)) {
            $issues += "$name`: the Development path '$($link.Path)' is not a directory."
        }

        $state = Get-VitraTargetState -Target $link.Target -Path $link.Path
        # The withdrawal removes the link to the earlier path first.
        if ($WithdrawnLinks -contains $state.Full) { continue }

        switch ($state.State) {
            'directory' { $issues += "$name`: '$($state.Full)' exists. Move it away, then switch again to link '$($link.Path)'." }
            'other-link' { $issues += "$name`: '$($state.Full)' links to '$($state.LinkTarget)', not '$($link.Path)'." }
        }
    }

    return , $issues
}

function Set-VitraSourceLinks {
    param($Build)

    foreach ($name in (Get-VitraSortedKeys $Build.Links)) {
        $link = $Build.Links[$name]
        $state = Get-VitraTargetState -Target $link.Target -Path $link.Path

        if ($state.State -eq 'missing') {
            New-VitraDirectory (Split-Path -Parent $state.Full)
            New-Item -ItemType Junction -Path $state.Full -Target $link.Path | Out-Null
            Write-VitraLine -Text 'Linked' -Style Good -Rest " $name`: $($state.Full) -> $($link.Path)"
        }
    }
}

# Run the body for an artifact. Its path is a line only with -Verbose. A
# failure prints it too, because the files of the artifact show what ran.
function Invoke-VitraWithArtifact {
    param($Build, [scriptblock]$Body)
    $line = "Artifact $($Build.Id): $($Build.Path)"
    Write-Verbose $line

    try {
        & $Body
    } catch {
        if ($VerbosePreference -ne 'Continue') { Write-VitraLine -Text $line }
        throw
    }
}

function Invoke-VitraPlan {
    param([string]$CoreRoot, [string]$MachineRoot)
    $build = Invoke-VitraBuild -CoreRoot $CoreRoot -MachineRoot $MachineRoot
    Invoke-VitraWithArtifact -Build $build -Body { Show-VitraPlan $build }
}

# The lines of chezmoi status, which names each target that differs.
function Get-VitraHomeStatus {
    param($Build)
    # Windows PowerShell turns redirected native errors into terminating ones.
    $ErrorActionPreference = 'Continue'
    $lines = @(& chezmoi @(@('status') + (Get-VitraChezmoiArguments $Build.Path)) 2>&1 | ForEach-Object { [string]$_ })
    return @{ ExitCode = $LASTEXITCODE; Lines = $lines }
}

# One plan line, as @{ Kind; Text }, for each home file, tool and source
# archive, and for each other target that an apply would change. A status line
# has two letters and the target. The first letter compares the target with
# what chezmoi wrote last. The second one tells what an apply does: A adds, M
# changes, D deletes and R runs.
function Get-VitraHomeChanges {
    param($Build, [string[]]$Status, [string[]]$Replaced = @())
    $differs = @{}

    foreach ($line in $Status) {
        if ($line -notmatch '^(.)([ADMR]) (.+)$') { continue }
        $differs[$Matches[3].Replace('\', '/').Trim('/').ToLowerInvariant()] = @{ Target = $Matches[3]; Edited = $Matches[1] -eq 'M'; Apply = $Matches[2] }
    }

    $kinds = @{ A = '+'; M = '~'; D = '~'; R = '~' }
    $notes = @{ A = ''; M = ''; D = ' (switch deletes it)'; R = ' (switch runs it)' }
    $declared = @()

    # The archive owns its directory, so a new source has a line for each file.
    foreach ($name in (Get-VitraSortedKeys $Build.Archives)) {
        $target = $Build.Archives[$name].Trim('/')
        $key = $target.ToLowerInvariant()
        $declared += $key
        $inside = @($differs.Keys | Where-Object { $_ -eq $key -or $_.StartsWith("$key/", [StringComparison]::Ordinal) })

        if ($inside.Count -eq 0) {
            @{ Kind = '='; Text = "source $name in ~/$target" }
        } elseif ($differs.ContainsKey($key) -and $differs[$key].Apply -eq 'A') {
            @{ Kind = '+'; Text = "source $name in ~/$target" }
        } else {
            $note = "$($inside.Count) of its entries differ"
            if ($Replaced -contains $Build.Archives[$name]) { $note += '; on this host before Vitra; switch asks first, and switch -Yes keeps a copy and replaces it' }
            @{ Kind = '~'; Text = "source $name in ~/$target ($note)" }
        }

        foreach ($entry in $inside) { $differs.Remove($entry) }
    }

    $files = @($Build.Receipt['Files'] | ForEach-Object { $_['Target'] }) + @($Build.Tools.Values | ForEach-Object { $_['Target'] })

    foreach ($target in ($files | Sort-Object)) {
        $key = $target.Trim('/').ToLowerInvariant()
        $declared += $key

        if (-not $differs.ContainsKey($key)) {
            @{ Kind = '='; Text = "home file ~/$target" }
            continue
        }

        $entry = $differs[$key]
        $note = $notes[$entry.Apply]
        $asks = ''
        if ($Replaced -contains $target) { $asks = '; switch asks first, and switch -Yes keeps a copy and replaces it' }
        if ($asks) { $note = " (on this host before Vitra$asks)" }
        if ($entry.Edited) { $note = " (edited on this host since the last apply$asks)" }
        @{ Kind = $kinds[$entry.Apply]; Text = "home file ~/$target$note" }
        $differs.Remove($key)
    }

    foreach ($key in (Get-VitraSortedKeys $differs)) {
        # The directory above a declared target comes with that target.
        if (@($declared | Where-Object { $_.StartsWith("$key/", [StringComparison]::Ordinal) }).Count -gt 0) { continue }
        $entry = $differs[$key]
        @{ Kind = $kinds[$entry.Apply]; Text = "home target ~/$($entry.Target)$($notes[$entry.Apply])" }
    }
}

function Show-VitraPlan {
    param($Build)
    $plan = New-VitraPlan
    $drift = Get-VitraPackageDrift $build.Config

    if ($drift.Failure) {
        Add-VitraChange $plan '-' "packages: the check failed, so the plan counts none: $($drift.Failure)"
    } else {
        foreach ($change in $drift.Changes) { Add-VitraChange $plan $change.Kind $change.Text }
    }

    $configHome = Get-VitraConfigHomeState $build.Config

    switch ($configHome.State) {
        'missing' { Add-VitraChange $plan '+' "User XDG_CONFIG_HOME '$($configHome.Desired)'" }
        'current' { Add-VitraChange $plan '=' "User XDG_CONFIG_HOME '$($configHome.Desired)'" }
        'different' { Add-VitraChange $plan '!' "User XDG_CONFIG_HOME is '$($configHome.Effective)', not '$($configHome.Desired)'. Change ConfigHome or the variable." }
    }

    $directory = Get-VitraUserBin $build

    if ($directory) {
        $kind = '='
        if (Get-VitraUserPathAddition $build) { $kind = '+' }
        Add-VitraChange $plan $kind "User PATH entry '$directory'"
    }

    $withdrawals = Get-VitraWithdrawals $build
    foreach ($note in $withdrawals.Notes) { Add-VitraChange $plan '-' $note }

    foreach ($entry in $withdrawals.Entries) {
        $kind = '-'
        if ($entry.Delete) { $kind = '~' }
        Add-VitraChange $plan $kind $entry.Text
    }

    foreach ($issue in (Get-VitraSourceIssues -Build $build -WithdrawnLinks (Get-VitraWithdrawnLinks $withdrawals))) { Add-VitraChange $plan '!' $issue }

    $modules = Get-VitraModuleState $build
    foreach ($issue in $modules.Blocking) { Add-VitraChange $plan '!' $issue }
    foreach ($warning in $modules.Warnings) { Add-VitraChange $plan '-' $warning }

    foreach ($install in $modules.Installs) {
        Add-VitraChange $plan '+' "PowerShell module '$($install.Id)' version '$($install.Pin.ModuleVersion)' in '$($install.VersionPath)'"
    }

    foreach ($path in $modules.Current) { Add-VitraChange $plan '=' "PowerShell module in '$path'" }

    foreach ($change in (Get-VitraModulePolicyChanges $build)) {
        $kind = '~'
        if ($change.Blocking) { $kind = '!' }
        Add-VitraChange $plan $kind $change.Message
    }

    foreach ($name in (Get-VitraSortedKeys $build.Links)) {
        $link = $build.Links[$name]
        $state = Get-VitraTargetState -Target $link.Target -Path $link.Path
        # Each other state is a source issue or a withdrawal above.
        if ($state.State -eq 'missing' -or (Get-VitraWithdrawnLinks $withdrawals) -contains $state.Full) { Add-VitraChange $plan '+' "link $name`: '$($state.Full)' -> '$($link.Path)'" }
        if ($state.State -eq 'linked') { Add-VitraChange $plan '=' "link $name`: '$($state.Full)' -> '$($link.Path)'" }
    }

    foreach ($change in (Get-VitraHerdrPluginDrift $build)) { Add-VitraChange $plan $change.Kind $change.Text }

    if (Test-VitraCommand 'chezmoi') {
        $status = Get-VitraHomeStatus $build
        if ($status.ExitCode -ne 0) { throw "'chezmoi status' failed with exit code $($status.ExitCode): $($status.Lines -join ' ')" }
        $found = @(Get-VitraReplacedFiles -Build $build -Withdrawals $withdrawals)
        foreach ($file in ($found | Where-Object { $_.ContainsKey('Error') })) { Add-VitraChange $plan '!' "~/$($file.Target) cannot be read: $($file.Error) Close the program that holds it." }
        $replaced = @($found | ForEach-Object { $_.Target })
        foreach ($change in (Get-VitraHomeChanges -Build $build -Status $status.Lines -Replaced $replaced)) { Add-VitraChange $plan $change.Kind $change.Text }
        # The diff prints the content of a file on the host, which can hold a secret.
        if ($VerbosePreference -eq 'Continue') { Invoke-VitraNative -Command 'chezmoi' -Arguments (@('diff', '--no-pager') + (Get-VitraChezmoiArguments $build.Path)) }
    } else {
        Add-VitraChange $plan '-' 'home files: chezmoi is not installed yet, so the plan counts none. Switch installs it first.'
    }

    Write-VitraPlanSummary $plan
    # The entry point reads it for the exit status.
    $script:VitraPlanConflicts = $plan.Conflicts
}

function Assert-VitraSwitchPreflight {
    param($Build, $ModuleState, $Withdrawals, [switch]$Yes)
    $issues = (Get-VitraSourceIssues -Build $Build -WithdrawnLinks (Get-VitraWithdrawnLinks $Withdrawals)) + $ModuleState.Blocking
    $configHome = Get-VitraConfigHomeState $Build.Config
    if ($configHome.State -eq 'different') { $issues += "XDG_CONFIG_HOME is '$($configHome.Effective)', not '$($configHome.Desired)'. Change ConfigHome or the variable." }
    $issues += @(Get-VitraModulePolicyChanges $Build | Where-Object { $_.Blocking } | ForEach-Object { $_.Message })

    $replaced = @(Get-VitraReplacedFiles -Build $Build -Withdrawals $Withdrawals)
    # Without the content, no copy and no comparison is possible.
    foreach ($file in ($replaced | Where-Object { $_.ContainsKey('Error') })) { $issues += "~/$($file.Target) cannot be read: $($file.Error) Close the program that holds it." }

    # chezmoi asks before it replaces what is below. Without an answer it
    # fails, and that failure would come after the package stage.
    if (-not $Yes -and -not (Test-VitraCanAsk)) {
        $named = @()
        $advice = 'nobody can answer the question of chezmoi. Run switch in a terminal, or add -Yes'

        foreach ($file in ($replaced | Where-Object { -not $_.ContainsKey('Error') })) {
            $named += $file.Target
            $issues += "~/$($file.Target) is not as Vitra made it, and $advice, which keeps a copy and replaces it."
        }

        if (Test-VitraCommand 'chezmoi') {
            # Vitra writes a file again that it deleted itself, with no question.
            $own = @(Get-VitraRestoreTargets $Build)

            foreach ($target in (Get-VitraAskedFiles $Build | Where-Object { $named -notcontains $_ -and $own -notcontains $_ })) {
                $issues += "~/$target changed or went since the last apply, and $advice, which writes it again."
            }
        }
    }

    if ($issues.Count -gt 0) {
        throw ("Switch changed nothing:" + [Environment]::NewLine + '  ' + ($issues -join ([Environment]::NewLine + '  ')))
    }
}

function Invoke-VitraSwitch {
    param([string]$CoreRoot, [string]$MachineRoot, [switch]$Update, [switch]$Yes)

    # The build is under the lock too, because an uninstall deletes artifacts.
    Invoke-VitraLocked -MutexKind 'state' -MutexPath (Get-VitraStateRoot) -MutexBody {
        $build = Invoke-VitraBuild -CoreRoot $CoreRoot -MachineRoot $MachineRoot

        Invoke-VitraWithArtifact -Build $build -Body {
            Invoke-VitraConvergence -Build $build -Revision (Get-VitraRevision $MachineRoot) -Update:$Update -Yes:$Yes
            if ($Update) { Write-VitraUpgradeFindings $build }
        }
    }
}

# Apply an artifact, from a build or from an earlier generation. $Revision is
# the revision of the machine repository that gave the artifact. The caller holds
# the state lock.
function Invoke-VitraConvergence {
    param($Build, [string]$Revision, [switch]$Update, [switch]$Yes)
    $moduleState = Get-VitraModuleState $build
    $withdrawals = Get-VitraWithdrawals $build
    Assert-VitraSwitchPreflight -Build $build -ModuleState $moduleState -Withdrawals $withdrawals -Yes:$Yes

    if (-not $moduleState.Documents) {
        Invoke-VitraDeployment -Build $build -ModuleState $moduleState -Withdrawals $withdrawals -Revision $revision -Update:$Update -Yes:$Yes
        return
    }

    # Local users can run multiple switches against one redirected path.
    # Hold the mutex through deployment so only one switch owns staging.
    $documents = $moduleState.Documents.TrimEnd('\')

    Invoke-VitraLocked -MutexKind 'modules' -MutexPath $documents -MutexBody {
        $moduleState = Get-VitraModuleState $build
        Assert-VitraSwitchPreflight -Build $build -ModuleState $moduleState -Withdrawals $withdrawals -Yes:$Yes

        if (-not [string]::Equals($moduleState.Documents.TrimEnd('\'), $documents, [StringComparison]::OrdinalIgnoreCase)) {
            throw 'Switch changed nothing: the Documents directory changed during preflight. Run switch again.'
        }

        Invoke-VitraDeployment -Build $build -ModuleState $moduleState -Withdrawals $withdrawals -Revision $revision -Update:$Update -Yes:$Yes
    }
}

function Invoke-VitraDeployment {
    param($Build, $ModuleState, $Withdrawals, [string]$Revision, [switch]$Update, [switch]$Yes)
    $state = Get-VitraStateRoot
    $pending = Join-Path $state 'pending.json'
    $earlier = @()
    # A switch that failed can have written home files. Keep its artifact
    # known, also after the next failure, so that those files count as Vitra's.
    try { $earlier = @(Get-VitraEarlierIds | Where-Object { $_ -ne $build.Id }) } catch { Write-Verbose "pending.json cannot be read: $($_.Exception.Message)" }
    $generations = Get-VitraGenerations
    if ($generations.Count -gt 0) { $earlier = @($earlier | Where-Object { $_ -ne $generations[-1].Id }) }
    $originals = @{}
    # -Yes applies without a question, so nobody can refuse a replacement.
    # The copy comes first: a failed copy then stops before any change.
    if ($Yes) { Save-VitraOriginals -Build $Build -Files @(Get-VitraReplacedFiles -Build $Build -Withdrawals $Withdrawals) -Saved $originals }
    # A declined agreement applies nothing of this artifact, so the record of
    # an earlier switch that did not end comes back then.
    $unfinished = ''
    if (Test-Path -LiteralPath $pending) { $unfinished = [IO.File]::ReadAllText($pending) }
    # Record the intent before a mutation; clear it after success.
    Write-VitraRecord $pending @{ Id = $build.Id; Started = (Get-Date).ToUniversalTime().ToString('o'); Earlier = $earlier }

    Set-VitraConfigHome $build.Config

    Invoke-VitraPackageStage -Build $Build -Update:$Update -Yes:$Yes

    if ($script:VitraExitCode -eq $script:VitraWinGetAgreementDeclined) {
        # WinGet applied nothing; this switch did not start. It is a failure:
        # install.ps1 and upgrade self read the status and go on after a 0.
        if ($unfinished) { [IO.File]::WriteAllText($pending, $unfinished) } else { Remove-Item -LiteralPath $pending -Force }
        throw 'Not applied: the WinGet configuration agreement was declined. Switch installed no package and wrote no home file. Run switch again and accept it, or add -Yes.'
    }

    Add-VitraUserPath $Build
    Update-VitraProcessPath

    if (-not (Test-VitraCommand 'chezmoi')) {
        throw 'chezmoi is not on PATH after the package stage. Declare twpayne.chezmoi or install chezmoi.'
    }

    if ($Build.Modules.Count -gt 0) { Write-VitraHeading 'PowerShell modules' }
    Set-VitraModulePolicies $build
    Install-VitraModules $ModuleState
    Write-VitraHeading 'Home files'

    # After the package stage: a declined WinGet agreement then deleted nothing.
    if ($Withdrawals) {
        Invoke-VitraWithdrawal $Withdrawals
        # A link that is still there would lead the archive into a worktree.
        $issues = Get-VitraSourceIssues $build
        if ($issues.Count -gt 0) { throw ("Switch stopped after the withdrawal:" + [Environment]::NewLine + '  ' + ($issues -join ([Environment]::NewLine + '  '))) }
    }

    Set-VitraSourceLinks $build
    Restore-VitraWithdrawn $build

    # A file can have changed during the package stage.
    if ($Yes) {
        $homeRoot = Get-VitraHomeRoot
        $asked = @(Get-VitraAskedFiles $Build | ForEach-Object { Join-Path $homeRoot ($_ -replace '/', '\') })
        # The copy comes directly before the apply that replaces the file.
        Save-VitraOriginals -Build $Build -Files @(Get-VitraReplacedFiles -Build $Build -Withdrawals $Withdrawals) -Saved $originals
        # -Yes answers each question of chezmoi with yes. The copies are there.
        if ($asked.Count -gt 0) { Invoke-VitraNative -Command 'chezmoi' -Arguments (@('apply', '--force') + $asked + (Get-VitraChezmoiArguments $build.Path)) }
    }

    $apply = @('apply') + (Get-VitraChezmoiArguments $build.Path)
    # chezmoi then prints each change as a diff, with the content of the files.
    if ($VerbosePreference -eq 'Continue') { $apply += '--verbose' }
    # Interactive apply asks before it replaces a file that differs.
    if (-not $Yes) { $apply += '--interactive' }
    Invoke-VitraNative -Command 'chezmoi' -Arguments $apply
    Set-VitraHerdrPlugins $Build

    $switched = (Get-Date).ToUniversalTime().ToString('o')
    Add-VitraGeneration -Id $build.Id -Revision $Revision -Switched $switched
    Write-VitraRecord (Join-Path $state 'current.json') @{ Id = $build.Id; Path = $build.Path; Revision = $Revision; Switched = $switched }

    # The apply ended, so it wrote each tool and each source directory.
    Add-VitraTaken $Build
    Remove-Item -LiteralPath $pending -Force
    Write-VitraLine -Text 'Switched' -Style Good -Rest " to $($build.Id)."
}
