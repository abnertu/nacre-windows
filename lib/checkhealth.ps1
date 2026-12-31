# checkhealth: report the problems that need attention. It changes nothing.
Set-StrictMode -Version Latest

# Windows defines these names in both scopes itself; PATH is merged.
$script:VitraBothScopeNames = @('Path', 'TEMP', 'TMP')

function Get-VitraEnvironmentIssues {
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

        foreach ($name in (Get-VitraSortedKeys $variables)) {
            if (-not $variables[$name]) { $issues += "$scope variable '$name' has an empty value." }
        }
    }

    $machineNames = @($MachineVariables.Keys | ForEach-Object { [string]$_ })

    foreach ($name in (Get-VitraSortedKeys $UserVariables)) {
        if ($script:VitraBothScopeNames -contains $name) { continue }

        if ($machineNames -contains $name) {
            $issues += "'$name' is defined in both Machine and User scopes; the User value wins."
        }
    }

    return , $issues
}

function Get-VitraCommandIssues {
    param([System.Collections.IDictionary]$Commands)
    $issues = @()

    foreach ($name in (Get-VitraSortedKeys $Commands)) {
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

function Get-VitraDefaultModulePath {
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

function Get-VitraModulePathIssues {
    param($Build, [string]$Documents)
    if ((Test-VitraAlternateHome) -or -not $Documents) { return }
    $editions = @($Build.Modules.Values | ForEach-Object { $_['Editions'] })
    $declaredDocuments = Get-VitraDocumentsDirectory

    foreach ($edition in @('Desktop', 'Core')) {
        if ($edition -notin $editions) { continue }
        $executable = Get-VitraPolicyExecutable $edition
        if (-not $executable) { continue }

        try {
            $entries = (Get-VitraDefaultModulePath $executable) -split [IO.Path]::PathSeparator
        } catch {
            "Could not check the default PSModulePath for PowerShell $edition."
            continue
        }

        $folder = $script:VitraModuleEditionFolders[$edition]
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
function New-VitraFinding {
    param([string]$Label, [string]$Fine, [string[]]$Problems = @(), [string[]]$Notes = @())
    foreach ($text in $Problems) { if ($text) { @{ State = 'warn'; Label = $Label; Text = $text } } }
    foreach ($text in $Notes) { if ($text) { @{ State = 'note'; Label = $Label; Text = $text } } }
    if (-not ($Problems + $Notes | Where-Object { $_ })) { @{ State = 'ok'; Label = $Label; Text = $Fine } }
}

function Get-VitraSwitchFinding {
    param($Build)
    $path = Join-Path (Get-VitraStateRoot) 'current.json'
    if (-not (Test-Path -LiteralPath $path)) { return (New-VitraFinding -Label 'switch' -Problems 'This host has no completed switch. Run vitra switch.') }
    $current = Read-VitraJson $path
    $problem = ''
    if ($current['Id'] -ne $Build.Id) { $problem = "The configuration changed since the last switch ($($current['Id']) -> $($Build.Id)). Run vitra switch." }
    New-VitraFinding -Label 'switch' -Problems $problem -Fine "the configuration matches the last switch ($($Build.Id))"
}

function Get-VitraPendingFinding {
    $path = Join-Path (Get-VitraStateRoot) 'pending.json'
    $problem = ''

    if (Test-Path -LiteralPath $path) {
        $pending = Read-VitraJson $path
        $problem = "The switch to $($pending['Id']) started at $($pending['Started']) and did not finish. Run vitra switch."
    }

    New-VitraFinding -Label 'pending' -Problems $problem -Fine 'no interrupted switch'
}

# A withdrawn home file that stays because it changed. plan and switch name it
# once; after that switch no generation declares it.
function Get-VitraKeptFinding {
    param($Build)
    $homeRoot = Get-VitraHomeRoot
    $declared = @($Build.Receipt['Files'] | ForEach-Object { $_['Target'] })

    foreach ($target in (Read-VitraWithdrawn).Kept) {
        if ($declared -contains $target -or -not (Test-Path -LiteralPath (Join-Path $homeRoot ($target -replace '/', '\')))) { continue }
        @{ State = 'note'; Label = 'withdrawn'; Text = "~/$target stays after its withdrawal, because it is not as Vitra made it. Delete it, or declare it again." }
    }
}

function Get-VitraPackageFinding {
    param($Build)
    $drift = Get-VitraPackageDrift $Build.Config
    $problems = @($drift.Changes | Where-Object { $_.Kind -ne '=' } | ForEach-Object { "$($_.Kind) $($_.Text)" })
    if ($drift.Failure) { $problems = "The package check failed: $($drift.Failure)" }
    New-VitraFinding -Label 'packages' -Problems $problems -Fine 'each declared package is installed'
}

function Get-VitraHomeFinding {
    param($Build)
    if (-not (Test-VitraCommand 'chezmoi')) { return (New-VitraFinding -Label 'home' -Problems 'chezmoi is not on PATH.') }
    $status = Get-VitraHomeStatus $Build
    $problems = @($status.Lines | ForEach-Object { "A home file differs from the artifact: $_" })
    if ($status.ExitCode -ne 0) { $problems = "chezmoi status failed with exit code $($status.ExitCode)." }

    New-VitraFinding -Label 'home' -Problems $problems -Fine 'the home files match the artifact'
}

function Get-VitraSourceFindings {
    param($Build)
    New-VitraFinding -Label 'sources' -Problems (Get-VitraSourceIssues $Build) -Fine 'each source directory has one owner'
    $names = @(Get-VitraSortedKeys $Build.Links)

    $missing = @(foreach ($name in $names) {
            $link = $Build.Links[$name]
            if ((Get-VitraTargetState -Target $link.Target -Path $link.Path).State -eq 'missing') { "$name is not linked to '$($link.Path)'. Run vitra switch." }
        })

    $fine = 'no Development links'
    if ($names.Count -gt 0) { $fine = "linked to a local worktree: $($names -join ', ')" }
    New-VitraFinding -Label 'develop' -Problems $missing -Fine $fine
}

function Get-VitraModuleFindings {
    param($Build)
    $modules = Get-VitraModuleState $Build
    $problems = @($modules.Blocking) + @(Get-VitraModulePathIssues -Build $Build -Documents $modules.Documents)

    foreach ($install in $modules.Installs) {
        $problems += "PowerShell module '$($install.Id)' version '$($install.Pin.ModuleVersion)' is missing from '$($install.VersionPath)'. Run vitra switch."
    }

    New-VitraFinding -Label 'modules' -Problems $problems -Notes $modules.Warnings -Fine 'each declared module version is installed'
    New-VitraFinding -Label 'policy' -Problems @(Get-VitraModulePolicyChanges $Build | ForEach-Object { $_.Message }) -Fine 'the execution policy lets each managed module load'
}

function Get-VitraEnvironmentFindings {
    param($Build)
    $configHome = Get-VitraConfigHomeState $Build.Config
    $problem = ''
    if (@('current', 'alternate') -notcontains $configHome.State) { $problem = "XDG_CONFIG_HOME is '$($configHome.Effective)', not '$($configHome.Desired)'." }
    New-VitraFinding -Label 'config' -Problems $problem -Fine "XDG_CONFIG_HOME is '$($configHome.Desired)'"

    $directory = Get-VitraUserPathAddition $Build
    $problem = ''
    if ($directory) { $problem = "'$directory' is not on the User PATH. Run vitra switch." }
    New-VitraFinding -Label 'path' -Problems $problem -Fine 'the User PATH holds the directory of the tools'
    New-VitraFinding -Label 'herdr' -Problems @(Get-VitraHerdrPluginDrift $Build | Where-Object { $_.Kind -ne '=' } | ForEach-Object { $_.Text }) -Fine 'each Herdr plugin is linked'

    # An alternate home is isolated from persistent user and machine settings.
    if (-not (Test-VitraAlternateHome)) {
        New-VitraFinding -Label 'env' -Problems (Get-VitraEnvironmentIssues) -Fine 'no broken, repeated or shadowed variable'
    }

    New-VitraFinding -Label 'commands' -Problems (Get-VitraCommandIssues $Build.Config['Checkhealth']['Commands']) -Fine 'each expected command is in one PATH directory'
}

# Print the findings. Return whether one of them is a problem.
function Write-VitraFinding {
    param($Finding)
    $styles = @{ ok = 'Good'; note = 'Waits'; warn = 'Attention' }
    Write-VitraLine -Text ('{0,-5}' -f $Finding.State) -Style $styles[$Finding.State] -Rest (' {0,-9} {1}' -f $Finding.Label, $Finding.Text)
}

# After upgrade system: an upgraded installer can add a PATH entry or a second
# copy of a command. Print what the environment checks find, and nothing for a
# healthy host. These checks ask WinGet nothing. The upgrade keeps its status.
function Write-VitraUpgradeFindings {
    param($Build)

    try {
        $findings = @(Get-VitraEnvironmentFindings $Build | Where-Object { $_.State -ne 'ok' })
    } catch {
        Write-Warning "The checks after the upgrade failed: $($_.Exception.Message)"
        return
    }

    if ($findings.Count -eq 0) { return }
    Write-VitraHeading 'After the upgrade'
    foreach ($finding in $findings) { Write-VitraFinding $finding }
}

function Invoke-VitraCheckhealth {
    param([string]$CoreRoot, [string]$MachineRoot)
    $build = Invoke-VitraBuild -CoreRoot $CoreRoot -MachineRoot $MachineRoot
    $problems = $false

    $checks = @(
        { Get-VitraSwitchFinding $build }
        { Get-VitraPendingFinding }
        { Get-VitraPackageFinding $build }
        { Get-VitraHomeFinding $build }
        { Get-VitraKeptFinding $build }
        { Get-VitraSourceFindings $build }
        { Get-VitraModuleFindings $build }
        { Get-VitraEnvironmentFindings $build }
        # An alternate home is isolated from the settings of the machine.
        { if (-not (Test-VitraAlternateHome)) { Get-VitraWslFinding -Config $build.Config } }
    )

    foreach ($check in $checks) {
        foreach ($finding in (& $check)) {
            if ($finding.State -eq 'warn') { $problems = $true }
            Write-VitraFinding $finding
        }
    }

    return $problems
}
