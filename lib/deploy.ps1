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
            Write-Host "Set User XDG_CONFIG_HOME to '$($configHome.Desired)'."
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
    param($Build)
    $issues = @()

    # An archive applied through a junction would replace the worktree,
    # .git included, because the archive owns its directory exactly.
    foreach ($name in (Get-VitraSortedKeys $Build.Archives)) {
        $state = Get-VitraTargetState -Target $Build.Archives[$name]

        if ($state.State -eq 'other-link') {
            $issues += "$name`: '$($state.Full)' is a link to '$($state.LinkTarget)'. Remove the link, then switch again."
        }
    }

    foreach ($name in (Get-VitraSortedKeys $Build.Links)) {
        $link = $Build.Links[$name]

        if (-not (Test-Path -LiteralPath $link.Path -PathType Container)) {
            $issues += "$name`: the Development path '$($link.Path)' is not a directory."
        }

        $state = Get-VitraTargetState -Target $link.Target -Path $link.Path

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
            Write-Host "Linked $name`: $($state.Full) -> $($link.Path)"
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
        if ($VerbosePreference -ne 'Continue') { Write-Host $line }
        throw
    }
}

function Invoke-VitraPlan {
    param([string]$CoreRoot, [string]$MachineRoot)
    $build = Invoke-VitraBuild -CoreRoot $CoreRoot -MachineRoot $MachineRoot
    Invoke-VitraWithArtifact -Build $build -Body { Show-VitraPlan $build }
}

function Show-VitraPlan {
    param($Build)
    $drift = Get-VitraPackageDrift $build.Config

    if ($drift.Failure) {
        Write-Warning "Package check skipped: $($drift.Failure)"
    } elseif ($drift.Lines.Count -eq 0) {
        Write-Host 'Packages: each declared package is installed.'
    } else {
        foreach ($line in $drift.Lines) { Write-Host $line }
    }

    $configHome = Get-VitraConfigHomeState $build.Config

    switch ($configHome.State) {
        'missing' { Write-Host "Switch sets User XDG_CONFIG_HOME to '$($configHome.Desired)'." }
        'different' { Write-Warning "Switch stops: XDG_CONFIG_HOME is '$($configHome.Effective)', not '$($configHome.Desired)'." }
    }

    $directory = Get-VitraUserPathAddition $build
    if ($directory) { Write-Host "Switch adds '$directory' to the User PATH." }

    foreach ($issue in (Get-VitraSourceIssues $build)) { Write-Warning "Switch stops: $issue" }

    $modules = Get-VitraModuleState $build
    foreach ($issue in $modules.Blocking) { Write-Warning "Switch stops: $issue" }
    foreach ($warning in $modules.Warnings) { Write-Warning $warning }

    foreach ($install in $modules.Installs) {
        Write-Host "Switch installs PowerShell module '$($install.Id)' version '$($install.Pin.ModuleVersion)' to '$($install.VersionPath)'."
    }

    foreach ($change in (Get-VitraModulePolicyChanges $build)) {
        if ($change.Blocking) { Write-Warning "Switch stops: $($change.Message)" } else { Write-Host $change.Message }
    }

    foreach ($name in (Get-VitraSortedKeys $build.Links)) {
        Write-Host "$name is linked to the Development path '$($build.Links[$name].Path)'."
    }

    foreach ($line in (Get-VitraHerdrPluginDrift $build)) { Write-Host $line }

    if (Test-VitraCommand 'chezmoi') {
        Invoke-VitraNative -Command 'chezmoi' -Arguments (@('diff', '--no-pager') + (Get-VitraChezmoiArguments $build.Path))
    } else {
        Write-Host 'chezmoi is not installed yet; switch installs it before the home diff.'
    }

    Write-Host 'Plan changes nothing.'
}

function Assert-VitraSwitchPreflight {
    param($Build, $ModuleState)
    $issues = (Get-VitraSourceIssues $Build) + $ModuleState.Blocking
    $configHome = Get-VitraConfigHomeState $Build.Config
    if ($configHome.State -eq 'different') { $issues += "XDG_CONFIG_HOME is '$($configHome.Effective)', not '$($configHome.Desired)'. Change ConfigHome or the variable." }
    $issues += @(Get-VitraModulePolicyChanges $Build | Where-Object { $_.Blocking } | ForEach-Object { $_.Message })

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
        }
    }
}

# Apply an artifact, from a build or from an earlier generation. $Revision is
# the revision of the machine repository that gave the artifact. The caller holds
# the state lock.
function Invoke-VitraConvergence {
    param($Build, [string]$Revision, [switch]$Update, [switch]$Yes)
    $moduleState = Get-VitraModuleState $build
    Assert-VitraSwitchPreflight -Build $build -ModuleState $moduleState

    if (-not $moduleState.Documents) {
        Invoke-VitraDeployment -Build $build -ModuleState $moduleState -Revision $revision -Update:$Update -Yes:$Yes
        return
    }

    # Local users can run multiple switches against one redirected path.
    # Hold the mutex through deployment so only one switch owns staging.
    $documents = $moduleState.Documents.TrimEnd('\')

    Invoke-VitraLocked -MutexKind 'modules' -MutexPath $documents -MutexBody {
        $moduleState = Get-VitraModuleState $build
        Assert-VitraSwitchPreflight -Build $build -ModuleState $moduleState

        if (-not [string]::Equals($moduleState.Documents.TrimEnd('\'), $documents, [StringComparison]::OrdinalIgnoreCase)) {
            throw 'Switch changed nothing: the Documents directory changed during preflight. Run switch again.'
        }

        Invoke-VitraDeployment -Build $build -ModuleState $moduleState -Revision $revision -Update:$Update -Yes:$Yes
    }
}

function Invoke-VitraDeployment {
    param($Build, $ModuleState, [string]$Revision, [switch]$Update, [switch]$Yes)
    $state = Get-VitraStateRoot
    $pending = Join-Path $state 'pending.json'
    # Record the intent before a mutation; clear it after success.
    Write-VitraRecord $pending @{ Id = $build.Id; Started = (Get-Date).ToUniversalTime().ToString('o') }

    Set-VitraConfigHome $build.Config

    Invoke-VitraPackageStage -Build $Build -Update:$Update -Yes:$Yes

    if ($script:VitraExitCode -eq $script:VitraWinGetAgreementDeclined) {
        # WinGet applied nothing; this switch did not start.
        Remove-Item -LiteralPath $pending -Force
        Write-Host 'Not applied: the WinGet configuration agreement was declined. Run switch again and accept it, or add -Yes.'
        return
    }

    Add-VitraUserPath $Build
    Update-VitraProcessPath

    if (-not (Test-VitraCommand 'chezmoi')) {
        throw 'chezmoi is not on PATH after the package stage. Declare twpayne.chezmoi or install chezmoi.'
    }

    if ($Build.Modules.Count -gt 0) { Write-Host '==> PowerShell modules' }
    Set-VitraModulePolicies $build
    Install-VitraModules $ModuleState
    Write-Host '==> Home files'
    Set-VitraSourceLinks $build
    $apply = @('apply') + (Get-VitraChezmoiArguments $build.Path)
    # Interactive apply asks before it replaces a file that differs.
    if (-not $Yes) { $apply += '--interactive' }
    Invoke-VitraNative -Command 'chezmoi' -Arguments $apply
    Set-VitraHerdrPlugins $Build

    $switched = (Get-Date).ToUniversalTime().ToString('o')
    Add-VitraGeneration -Id $build.Id -Revision $Revision -Switched $switched
    Write-VitraRecord (Join-Path $state 'current.json') @{ Id = $build.Id; Path = $build.Path; Revision = $Revision; Switched = $switched }

    Remove-Item -LiteralPath $pending -Force
    Write-Host "Switched to $($build.Id)."
}
