# checkhealth: report the problems that need attention. It changes nothing.
Set-StrictMode -Version Latest

# Windows defines these names in both scopes itself; PATH is merged.
$script:NwBothScopeNames = @('Path', 'TEMP', 'TMP')

function Get-NwEnvironmentIssues {
    param(
        [System.Collections.IDictionary]$MachineVariables = [Environment]::GetEnvironmentVariables('Machine'),
        [System.Collections.IDictionary]$UserVariables = [Environment]::GetEnvironmentVariables('User'),
        [scriptblock]$TestDirectory = { param($Path) Test-Path -LiteralPath $Path -PathType Container }
    )

    $issues = @()
    $seen = @{}

    foreach ($scope in @('Machine', 'User')) {
        $variables = $MachineVariables
        if ($scope -eq 'User') { $variables = $UserVariables }
        $raw = $null
        foreach ($name in $variables.Keys) { if ([string]$name -ieq 'Path') { $raw = $variables[$name] } }
        if (-not $raw) { continue }

        foreach ($entry in ([string]$raw -split ';')) {
            $trimmed = $entry.Trim()
            if (-not $trimmed) { continue }
            $expanded = [Environment]::ExpandEnvironmentVariables($trimmed)
            $key = $expanded.Replace('/', '\').TrimEnd('\').ToLowerInvariant()

            if ($seen.ContainsKey($key)) {
                $issues += "$scope PATH repeats a $($seen[$key]) PATH entry: $trimmed"
            } else {
                $seen[$key] = $scope
            }

            if (-not (& $TestDirectory $expanded)) {
                $issues += "$scope PATH entry does not exist: $trimmed"
            }
        }
    }

    # An empty value is usually a failed deletion: from PowerShell, $null
    # passed to SetEnvironmentVariable is stored as "".
    foreach ($scope in @('Machine', 'User')) {
        $variables = $MachineVariables
        if ($scope -eq 'User') { $variables = $UserVariables }

        foreach ($name in (Get-NwSortedKeys $variables)) {
            if (-not $variables[$name]) { $issues += "$scope variable '$name' has an empty value." }
        }
    }

    $machineNames = @($MachineVariables.Keys | ForEach-Object { [string]$_ })

    foreach ($name in (Get-NwSortedKeys $UserVariables)) {
        if ($script:NwBothScopeNames -contains $name) { continue }

        if ($machineNames -contains $name) {
            $issues += "'$name' is defined in both Machine and User scopes; the User value wins."
        }
    }

    return , $issues
}

function Get-NwCommandIssues {
    param([System.Collections.IDictionary]$Commands)
    $issues = @()

    foreach ($name in (Get-NwSortedKeys $Commands)) {
        if (-not $Commands[$name]) { continue }
        $paths = @(Get-Command -Name $name -CommandType Application -All -ErrorAction SilentlyContinue | ForEach-Object { $_.Source })
        # One installation can expose foo.exe and foo.cmd in one directory.
        $directories = @($paths | ForEach-Object { Split-Path -Parent $_ } | Sort-Object -Unique)

        if ($paths.Count -eq 0) {
            $issues += "'$name' is not on PATH."
        } elseif ($directories.Count -gt 1) {
            $issues += "'$name' is in more than one PATH directory: $($directories -join '; ')"
        }
    }

    return , $issues
}

function Get-NwDefaultModulePath {
    param([string]$Executable)
    # Clear the inherited path before PowerShell computes its startup defaults.
    $start = [Diagnostics.ProcessStartInfo]::new()
    $start.FileName = $Executable
    $start.Arguments = '-NoProfile -NonInteractive -Command "[Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($env:PSModulePath))"'
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    [void]$start.EnvironmentVariables.Remove('PSModulePath')
    $process = [Diagnostics.Process]::Start($start)

    try {
        $errors = $process.StandardError.ReadToEndAsync()
        $output = $process.StandardOutput.ReadToEnd()
        $process.WaitForExit()

        if ($process.ExitCode -ne 0 -or $errors.GetAwaiter().GetResult()) {
            throw 'Could not read the default module path.'
        }

        return [Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($output.Trim()))
    } finally {
        $process.Dispose()
    }
}

function Get-NwModulePathIssues {
    param($Build, [string]$Documents)
    if ((Test-NwAlternateHome) -or -not $Documents) { return }
    $editions = @($Build.Modules.Values | ForEach-Object { $_['Editions'] })
    $declaredDocuments = Get-NwDocumentsDirectory

    foreach ($edition in @('Desktop', 'Core')) {
        if ($edition -notin $editions) { continue }
        $executable = Get-NwPolicyExecutable $edition
        if (-not $executable) { continue }

        try {
            $entries = (Get-NwDefaultModulePath $executable) -split [IO.Path]::PathSeparator
        } catch {
            "Could not check the default PSModulePath for PowerShell $edition."
            continue
        }

        $folder = $script:NwModuleEditionFolders[$edition]
        $root = Join-Path (Join-Path $Documents $folder) 'Modules'
        $declaredRoot = Join-Path (Join-Path $declaredDocuments $folder) 'Modules'

        $matched = $entries | Where-Object {
            $entry = $_.Trim().Replace('/', '\').TrimEnd('\')

            [string]::Equals($entry, $root, [StringComparison]::OrdinalIgnoreCase) -or
            [string]::Equals($entry, $declaredRoot, [StringComparison]::OrdinalIgnoreCase)
        } | Select-Object -First 1

        if (-not $matched) { "PowerShell $edition default PSModulePath does not include '$root'." }
    }
}

# The findings of one check: a warn line for each problem, a note line for
# each advice, or one ok line with the healthy state.
function New-NwFinding {
    param([string]$Label, [string]$Fine, [string[]]$Problems = @(), [string[]]$Notes = @())
    foreach ($text in $Problems) { if ($text) { @{ State = 'warn'; Label = $Label; Text = $text } } }
    foreach ($text in $Notes) { if ($text) { @{ State = 'note'; Label = $Label; Text = $text } } }
    if (-not ($Problems + $Notes | Where-Object { $_ })) { @{ State = 'ok'; Label = $Label; Text = $Fine } }
}

function Get-NwSwitchFinding {
    param($Build)
    $path = Join-Path (Get-NwStateRoot) 'current.json'
    if (-not (Test-Path -LiteralPath $path)) { return (New-NwFinding -Label 'switch' -Problems 'This host has no completed switch. Run nacre switch.') }
    $current = Read-NwJson $path
    $problem = ''
    if ($current['Id'] -ne $Build.Id) { $problem = "The configuration changed since the last switch ($($current['Id']) -> $($Build.Id)). Run nacre switch." }
    New-NwFinding -Label 'switch' -Problems $problem -Fine "the configuration matches the last switch ($($Build.Id))"
}

function Get-NwPendingFinding {
    $path = Join-Path (Get-NwStateRoot) 'pending.json'
    $problem = ''

    if (Test-Path -LiteralPath $path) {
        $pending = Read-NwJson $path
        $problem = "The switch to $($pending['Id']) started at $($pending['Started']) and did not finish. Run nacre switch."
    }

    New-NwFinding -Label 'pending' -Problems $problem -Fine 'no interrupted switch'
}

function Get-NwPackageFinding {
    param($Build)
    $drift = Get-NwPackageDrift $Build.Config
    $problems = $drift.Lines
    if ($drift.Failure) { $problems = "The package check failed: $($drift.Failure)" }
    New-NwFinding -Label 'packages' -Problems $problems -Fine 'each declared package is installed'
}

function Get-NwHomeFinding {
    param($Build)
    if (-not (Test-NwCommand 'chezmoi')) { return (New-NwFinding -Label 'home' -Problems 'chezmoi is not on PATH.') }
    $status = @(& chezmoi @(@('status') + (Get-NwChezmoiArguments $Build.Path)) 2>&1 | ForEach-Object { [string]$_ })
    $problems = @()

    if ($LASTEXITCODE -ne 0) {
        $problems = "chezmoi status failed with exit code $LASTEXITCODE."
    } elseif ($status.Count -gt 0) {
        $problems = @($status | ForEach-Object { "A home file differs from the artifact: $_" })
    }

    New-NwFinding -Label 'home' -Problems $problems -Fine 'the home files match the artifact'
}

function Get-NwSourceFindings {
    param($Build)
    New-NwFinding -Label 'sources' -Problems (Get-NwSourceIssues $Build) -Fine 'each source directory has one owner'
    $names = @(Get-NwSortedKeys $Build.Links)

    $missing = @(foreach ($name in $names) {
            $link = $Build.Links[$name]
            if ((Get-NwTargetState -Target $link.Target -Path $link.Path).State -eq 'missing') { "$name is not linked to '$($link.Path)'. Run nacre switch." }
        })

    $fine = 'no Development links'
    if ($names.Count -gt 0) { $fine = "linked to a local worktree: $($names -join ', ')" }
    New-NwFinding -Label 'develop' -Problems $missing -Fine $fine
}

function Get-NwModuleFindings {
    param($Build)
    $modules = Get-NwModuleState $Build
    $problems = @($modules.Blocking) + @(Get-NwModulePathIssues -Build $Build -Documents $modules.Documents)

    foreach ($install in $modules.Installs) {
        $problems += "PowerShell module '$($install.Id)' version '$($install.Pin.ModuleVersion)' is missing from '$($install.VersionPath)'. Run nacre switch."
    }

    New-NwFinding -Label 'modules' -Problems $problems -Notes $modules.Warnings -Fine 'each declared module version is installed'
    New-NwFinding -Label 'policy' -Problems @(Get-NwModulePolicyChanges $Build | ForEach-Object { $_.Message }) -Fine 'the execution policy lets each managed module load'
}

function Get-NwEnvironmentFindings {
    param($Build)
    $configHome = Get-NwConfigHomeState $Build.Config
    $problem = ''
    if (@('current', 'alternate') -notcontains $configHome.State) { $problem = "XDG_CONFIG_HOME is '$($configHome.Effective)', not '$($configHome.Desired)'." }
    New-NwFinding -Label 'config' -Problems $problem -Fine "XDG_CONFIG_HOME is '$($configHome.Desired)'"

    $directory = Get-NwUserPathAddition $Build
    $problem = ''
    if ($directory) { $problem = "'$directory' is not on the User PATH. Run nacre switch." }
    New-NwFinding -Label 'path' -Problems $problem -Fine 'the User PATH holds the directory of the tools'
    New-NwFinding -Label 'herdr' -Problems @(Get-NwHerdrPluginDrift $Build) -Fine 'each Herdr plugin is linked'

    # An alternate home is isolated from persistent user and machine settings.
    if (-not (Test-NwAlternateHome)) {
        New-NwFinding -Label 'env' -Problems (Get-NwEnvironmentIssues) -Fine 'no broken, repeated or shadowed variable'
    }

    New-NwFinding -Label 'commands' -Problems (Get-NwCommandIssues $Build.Config['Checkhealth']['Commands']) -Fine 'each expected command is in one PATH directory'
}

# Print the findings. Return whether one of them is a problem.
function Invoke-NwCheckhealth {
    param([string]$CoreRoot, [string]$MachineRoot)
    $build = Invoke-NwBuild -CoreRoot $CoreRoot -MachineRoot $MachineRoot
    $colors = @{ ok = 'Green'; note = 'Cyan'; warn = 'Yellow' }
    $problems = $false

    $checks = @(
        { Get-NwSwitchFinding $build }
        { Get-NwPendingFinding }
        { Get-NwPackageFinding $build }
        { Get-NwHomeFinding $build }
        { Get-NwSourceFindings $build }
        { Get-NwModuleFindings $build }
        { Get-NwEnvironmentFindings $build }
    )

    foreach ($check in $checks) {
        foreach ($finding in (& $check)) {
            if ($finding.State -eq 'warn') { $problems = $true }
            Write-Host ('{0,-5} ' -f $finding.State) -ForegroundColor $colors[$finding.State] -NoNewline
            Write-Host ('{0,-9} {1}' -f $finding.Label, $finding.Text)
        }
    }

    return $problems
}
