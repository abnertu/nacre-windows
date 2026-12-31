# Plan, switch and checkhealth against fake winget and chezmoi.

Test 'switch applies the built artifact and records it' {
    $root = New-TestMachine -WithoutRoleModules
    $artifact = Invoke-TestBuild $root
    $result = Invoke-Vitra -Root $root -Arguments @('switch')
    Assert-Success $result
    $escaped = [regex]::Escape($artifact)
    Assert-Match $result.Log 'winget configure -f \S*state\\packages\.winget'
    Assert-Match $result.Log "chezmoi apply --source $escaped\\home --destination .* --interactive"
    $current = Read-TestText (Join-Path $root 'state\current.json')
    Assert-Match $current ([regex]::Escape((Split-Path -Leaf $artifact)))
    Assert-True (-not (Test-Path (Join-Path $root 'state\pending.json'))) 'The pending marker remains after success.'
}

Test 'upgrade system -Yes upgrades packages and skips prompts' {
    $root = New-TestMachine -WithoutRoleModules
    $result = Invoke-Vitra -Root $root -Arguments @('upgrade', 'system', '-Yes')
    Assert-Success $result
    Assert-Match $result.Log 'packages\.winget --suppress-initial-details --accept-configuration-agreements'
    Assert-NoMatch $result.Log '--interactive'

    Assert-Failure (Invoke-Vitra -Root $root -Arguments @('update')) "Unknown command 'update'"

    foreach ($arguments in @(@('upgrade'), @('upgrade', 'everything'))) {
        Assert-Failure (Invoke-Vitra -Root $root -Arguments $arguments) 'Usage: upgrade system'
    }
}

Test 'switch and upgrade system skip WinGet when each package is installed and current' {
    $root = New-TestMachine -WithoutRoleModules

    $environment = @{
        VITRA_FAKE_WINGET_EXPORT   = (New-TestInstalledExport $root)
        VITRA_FAKE_WINGET_UPGRADES = (New-TestUpgradeTable -Root $root -Ids @('Not.Declared'))
    }

    foreach ($arguments in @(@('switch'), @('upgrade', 'system', '-Yes'))) {
        [IO.File]::WriteAllText((Join-Path $root 'log.txt'), '')
        $result = Invoke-Vitra -Root $root -Arguments $arguments -Environment $environment
        Assert-Success $result
        Assert-NoMatch $result.Log 'winget configure' "from $arguments"
        Assert-Match $result.Output 'Nothing to install'
        Assert-Match $result.Log 'chezmoi apply'
    }
}

$script:DriftPackages = "'Fixture.Missing' = `$true; 'Fixture.HeldMissing' = @{ Enable = `$true; Hold = `$true }; 'Fixture.Pinned' = @{ Enable = `$true; Version = '2.0' }; 'Fixture.PinnedOld' = @{ Enable = `$true; Version = '1.0' }; 'Fixture.Held' = @{ Enable = `$true; Hold = `$true }; 'Fixture.Old' = `$true; 'Fixture.New' = `$true"

function New-TestDriftEnvironment {
    param([string]$Root)

    return @{
        VITRA_FAKE_WINGET_EXPORT   = (New-TestInstalledExport -Root $Root -Without 'Fixture.Missing', 'Fixture.HeldMissing' -Versions @{ 'Fixture.Pinned' = '1.0' })
        VITRA_FAKE_WINGET_UPGRADES = (New-TestUpgradeTable -Root $Root -Ids @('Fixture.PinnedOld', 'Fixture.Held', 'Fixture.Old', 'Fixture.Newer'))
    }
}

Test 'switch configures only missing packages and wrong pinned versions' {
    $root = New-TestMachine -WithoutRoleModules -Settings "    Packages = @{ $script:DriftPackages }"
    Assert-Success (Invoke-Vitra -Root $root -Arguments @('switch') -Environment (New-TestDriftEnvironment $root))
    $ids = Get-TestConfiguredIds $root
    Assert-True ($ids -eq 'Fixture.HeldMissing Fixture.Missing Fixture.Pinned') "Switch configured '$ids'."
}

Test 'upgrade system also configures outdated packages without a pin or a hold' {
    $root = New-TestMachine -WithoutRoleModules -Settings "    Packages = @{ $script:DriftPackages }"
    $result = Invoke-Vitra -Root $root -Arguments @('upgrade', 'system', '-Yes') -Environment (New-TestDriftEnvironment $root)
    Assert-Success $result
    # WinGet prints the name of a unit when it starts.
    $names = @([regex]::Matches((Read-TestText (Join-Path $root 'log.txt.configure')), "(?m)^    name: '(.+)'") | ForEach-Object { $_.Groups[1].Value })
    $expected = @('1/4 install Fixture.HeldMissing', '2/4 install Fixture.Missing', '3/4 upgrade Fixture.Old', '4/4 change Fixture.Pinned')
    Assert-True (($names -join ';') -ceq ($expected -join ';')) "The units have the names '$($names -join ';')'."

    # Without useLatest, WinGet DSC accepts the old version.
    $latest = @([regex]::Matches((Read-TestText (Join-Path $root 'log.txt.configure')), "id: '([^']+)'
      source: 'winget'
      useLatest: true") | ForEach-Object { $_.Groups[1].Value })

    Assert-True (($latest -join ' ') -ceq 'Fixture.Missing Fixture.Old') "useLatest is set for '$latest'."
    foreach ($line in $expected) { Assert-Match $result.Output "(?m)^  $([regex]::Escape($line))" }
    Assert-Match $result.Output '(?m)^  4/4 change Fixture\.Pinned 1\.0 -> 2\.0'
    Assert-Match $result.Output 'elevation'
    Assert-Match $result.Output '(?s)==> Packages.*==> Home files'
    $ids = Get-TestConfiguredIds $root
    Assert-True ($ids -eq 'Fixture.HeldMissing Fixture.Missing Fixture.Old Fixture.Pinned') "Upgrade configured '$ids'."
}

Test 'a WinGet query that fails runs again, then every package is configured' {
    $root = New-TestMachine -WithoutRoleModules -Settings "    Packages = @{ 'Fixture.Missing' = `$true }"
    $fail = Join-Path $root 'fail'
    $environment = @{ VITRA_FAKE_WINGET_EXPORT = (New-TestInstalledExport -Root $root -Without 'Fixture.Missing'); VITRA_FAKE_WINGET_FAIL = $fail }

    Set-TestFile (Join-Path $fail '1') 'x'
    $result = Invoke-Vitra -Root $root -Arguments @('plan') -Environment $environment
    Assert-Match $result.Output '\+ package Fixture\.Missing \(missing'

    Set-TestFile (Join-Path $fail '1') 'x'
    Assert-Success (Invoke-Vitra -Root $root -Arguments @('switch') -Environment $environment)
    $ids = Get-TestConfiguredIds $root
    Assert-True ($ids -eq 'Fixture.Missing') "After one failure, switch configured '$ids'."

    foreach ($name in '1', '2') { Set-TestFile (Join-Path $fail $name) 'x' }
    $result = Invoke-Vitra -Root $root -Arguments @('switch') -Environment $environment
    Assert-Success $result
    Assert-Match (Get-TestConfiguredIds $root) 'Fixture\.Missing .*Git\.Git'
    Assert-Match $result.Log 'winget configure -f \S*\\configuration\.winget'
    Assert-Match $result.Output 'WinGet query failed'

    # Only the update document upgrades a package.
    foreach ($name in '1', '2') { Set-TestFile (Join-Path $fail $name) 'x' }
    Assert-Success (Invoke-Vitra -Root $root -Arguments @('upgrade', 'system') -Environment $environment)
    Assert-Match (Read-TestText (Join-Path $root 'log.txt.configure')) "id: 'Git\.Git'\s+source: 'winget'\s+useLatest: true"
}

Test 'a command refuses an option that it does not use' {
    $root = New-TestMachine -WithoutRoleModules

    $cases = @(
        @{ Arguments = @('plan', '-Yes'); Error = "'plan' takes no -Yes" }
        @{ Arguments = @('switch', '-Yes', '-Rev', 'x'); Error = "'switch' takes no -Rev" }
        @{ Arguments = @('upgrade', 'system', '-Version', '1.0'); Error = "'upgrade' takes no -Version" }
        @{ Arguments = @('status', '-Json'); Error = "'status' takes no -Json" }
    )

    foreach ($case in $cases) { Assert-Failure (Invoke-Vitra -Root $root -Arguments $case.Arguments) $case.Error }
    Assert-True (-not (Get-ChildItem (Join-Path $root 'state'))) 'A refused command wrote to the state directory.'
}

Test 'a declined WinGet agreement applies nothing and is a failure' {
    $root = New-TestMachine -WithoutRoleModules
    $result = Invoke-Vitra -Root $root -Arguments @('switch') -Environment @{ VITRA_FAKE_WINGET_EXIT = '-1978286069' }
    Assert-Failure $result 'agreement was declined'
    Assert-NoMatch $result.Log 'chezmoi apply'
    Assert-True (-not (Test-Path (Join-Path $root 'state\pending.json'))) 'A declined switch kept the pending marker.'
    Assert-True (-not (Test-Path (Join-Path $root 'state\current.json'))) 'A declined switch recorded an artifact.'
}

Test 'a failed package stage stops before the home stage and checkhealth reports it' {
    $root = New-TestMachine -WithoutRoleModules
    $result = Invoke-Vitra -Root $root -Arguments @('switch') -Environment @{ VITRA_FAKE_WINGET_EXIT = '-2147467259' }
    Assert-Failure $result '0x80004005'
    Assert-Failure $result 'winget --info'
    Assert-NoMatch $result.Log 'chezmoi apply'
    Assert-True (Test-Path (Join-Path $root 'state\pending.json')) 'No pending marker after a failed switch.'
    Assert-True (-not (Test-Path (Join-Path $root 'state\current.json'))) 'A failed switch recorded an artifact.'
    Assert-Failure (Invoke-Vitra -Root $root -Arguments @('checkhealth')) 'warn +pending +The switch to .* did not finish'
}

Test 'plan reports package drift from winget export and changes nothing' {
    $packages = "'Fixture.Pinned' = @{ Enable = `$true; Version = '2.0' }; 'Fixture.Missing' = `$true; 'Fixture.Old' = `$true; 'Fixture.Gone' = @{ Enable = `$true; Version = '3.0' }; 'Fixture.Unexported' = `$true"
    $root = New-TestMachine -WithoutRoleModules -Settings "    Role = 'minimal'`n    Packages = @{ $packages }"
    # Without versions, export lists every matched package. With versions, it
    # leaves out a package whose installed version the source no longer offers.
    $present = Join-Path $root 'present.json'
    Set-TestFile $present '{"Sources":[{"SourceDetails":{"Name":"winget"},"Packages":[{"PackageIdentifier":"Fixture.Pinned"},{"PackageIdentifier":"Fixture.Old"},{"PackageIdentifier":"Fixture.Gone"}]}]}'
    $versioned = Join-Path $root 'versioned.json'
    Set-TestFile $versioned '{"Sources":[{"SourceDetails":{"Name":"winget"},"Packages":[{"PackageIdentifier":"Fixture.Pinned","Version":"1.0"}]}]}'
    # winget list matches an installed package that export leaves out.
    $environment = @{ VITRA_FAKE_WINGET_EXPORT = $present; VITRA_FAKE_WINGET_EXPORT_VERSIONS = $versioned; VITRA_FAKE_WINGET_INSTALLED = 'Fixture.Unexported' }
    $result = Invoke-Vitra -Root $root -Arguments @('plan') -Environment $environment
    Assert-Success $result
    Assert-Match $result.Output '(?m)^~ package Fixture\.Pinned 1\.0, declared 2\.0'
    Assert-Match $result.Output '(?m)^\+ package Fixture\.Missing \(missing'
    Assert-Match $result.Output '(?m)^~ package Fixture\.Gone: the installed version is not the declared 3\.0'
    Assert-NoMatch $result.Output 'Fixture\.Old'
    Assert-NoMatch $result.Output 'Fixture\.Unexported'
    Assert-Match $result.Log 'winget list --id Fixture\.Unexported --exact --source winget'
    Assert-Match $result.Log 'winget export -o'
    Assert-NoMatch $result.Log 'winget (configure|upgrade)'
    # The diff shows the content of home files, so only -Verbose asks for it.
    Assert-NoMatch $result.Log 'chezmoi diff'
    Assert-Match (Invoke-Vitra -Root $root -Arguments @('plan', '-Verbose') -Environment $environment).Log 'chezmoi diff --no-pager'
    Assert-NoMatch $result.Log 'chezmoi apply'
    Assert-True (-not (Test-Path (Join-Path $root 'state\current.json'))) 'Plan recorded an artifact.'
    Assert-Failure (Invoke-Vitra -Root $root -Arguments @('checkhealth') -Environment $environment) 'warn +packages +\+ package Fixture\.Missing'
}

Test 'a failed command prints one line with its message, and the stack only with -Verbose' {
    $root = New-TestMachine -WithoutRoleModules -Settings "    Packages = @{ 'Fixture.Odd' = @{ Version = 2 } }"
    # The error view of PowerShell names the file and the line of the throw.
    $position = '(vitra-core|configuration)\.ps1:(line)?\d'

    foreach ($arguments in @('frobnicate'), @('build')) {
        $result = Invoke-Vitra -Root $root -Arguments $arguments
        Assert-True ($result.ExitCode -eq 1) "'$arguments' exits with $($result.ExitCode)."
        $flat = $result.Output -replace '\s+', ''
        Assert-Match $flat 'vitra:(Unknowncommand|Invalidconfiguration|.*Versionmustbeastring)'
        Assert-NoMatch $flat $position "from '$arguments'"
    }

    $verbose = (Invoke-Vitra -Root $root -Arguments @('frobnicate', '-Verbose')).Output -replace '\s+', ''
    Assert-Match $verbose $position 'with -Verbose'
    # The text of a command that prints to the output stays free of the error.
    # Windows PowerShell turns a redirected native error into a terminating one.
    $ErrorActionPreference = 'Continue'
    $json = & $script:Shell -NoProfile -NonInteractive -File (Join-Path $script:CoreRoot 'vitra-core.ps1') frobnicate 2>$null
    Assert-True (-not $json) "The output holds the error: $json"
}

Test 'plan marks each change, lists an unchanged resource only with -Verbose and ends with the counts' {
    $root = New-TestMachine -WithoutRoleModules -Settings "    Role = 'minimal'`n    Packages = @{ 'Fixture.Missing' = `$true }" -HomeFiles @{ '.vimrc' = "set number`n"; '.config\fixture\new.toml' = "a = 1`n" }
    $status = Join-Path $root 'status.txt'
    # The home has an edited .vimrc and no .config. The profile of the core is current.
    Set-TestFile $status "MM .vimrc`n A .config`n A .config/fixture`n A .config/fixture/new.toml`n"
    $environment = @{ VITRA_FAKE_WINGET_EXPORT = (New-TestInstalledExport -Root $root -Without 'Fixture.Missing'); VITRA_FAKE_CHEZMOI_STATUS = $status }

    $result = Invoke-Vitra -Root $root -Arguments @('plan') -Environment $environment
    Assert-Success $result
    Assert-Match $result.Output '(?m)^\+ package Fixture\.Missing \(missing'
    Assert-Match $result.Output '(?m)^~ home file ~/\.vimrc \(edited on this host'
    Assert-Match $result.Output '(?m)^\+ home file ~/\.config/fixture/new\.toml\r?$'
    Assert-NoMatch $result.Output '(?m)^= |home target' 'without -Verbose'
    $lines = @($result.Output -split "`r?`n" | Where-Object { $_.Trim() })
    Assert-Match $lines[-1] '^Plan: 3 changes, [1-9]\d* unchanged\.$'
    $unchanged = [int]([regex]::Match($lines[-1], '(\d+) unchanged').Groups[1].Value)

    $verbose = Invoke-Vitra -Root $root -Arguments @('plan', '-Verbose') -Environment $environment
    Assert-Match $verbose.Output '(?m)^= package Git\.Git\r?$'
    Assert-Match $verbose.Output '(?m)^= home file ~/\.config/powershell/profile\.ps1\r?$'
    $same = @($verbose.Output -split "`r?`n" | Where-Object { $_ -match '^= ' })
    Assert-True ($same.Count -eq $unchanged) "The plan counts $unchanged unchanged resources and lists $($same.Count)."
}

Test 'plan and switch print the artifact path only with -Verbose or with a failure' {
    $root = New-TestMachine -WithoutRoleModules
    # Windows PowerShell wraps a long verbose line before the path.
    $line = 'Artifact [0-9a-fA-F]+:\s+\S'

    foreach ($command in @('plan'), @('switch', '-Yes')) {
        $quiet = Invoke-Vitra -Root $root -Arguments $command
        Assert-Success $quiet
        Assert-NoMatch $quiet.Output $line "from '$command'"
        Assert-Match (Invoke-Vitra -Root $root -Arguments ($command + '-Verbose')).Output $line "from '$command -Verbose'"
        Assert-Failure (Invoke-Vitra -Root $root -Arguments $command -Environment @{ VITRA_FAKE_CHEZMOI_EXIT = '1' }) $line
    }
}

Test 'upgrade system prints the findings about the environment, and keeps its status' {
    $root = New-TestMachine -WithoutRoleModules -Settings "    Checkhealth = @{ Commands = @{ git = `$false; chezmoi = `$true; nvim = `$false; node = `$false; pwsh = `$false } }"
    $quiet = Invoke-Vitra -Root $root -Arguments @('upgrade', 'system', '-Yes')
    Assert-Success $quiet
    Assert-NoMatch $quiet.Output '(?m)^ok |commands ' 'with one copy of the command'

    # A second copy of a command, as an upgraded installer can leave it.
    $second = Join-Path $root 'bin2'
    New-Item -ItemType Directory -Path $second | Out-Null
    Copy-Item -LiteralPath (Join-Path $root 'bin\chezmoi.cmd') -Destination $second
    $result = Invoke-Vitra -Root $root -Arguments @('upgrade', 'system', '-Yes') -Environment @{ Path = "$(Join-Path $root 'bin');$second;$env:Path" }
    Assert-Success $result
    Assert-Match $result.Output "(?m)^warn  commands  'chezmoi' is in more than one PATH directory"
    Assert-NoMatch $result.Output '(?m)^ok ' 'after an upgrade'
    Assert-NoMatch (Invoke-Vitra -Root $root -Arguments @('switch', '-Yes') -Environment @{ Path = "$(Join-Path $root 'bin');$second;$env:Path" }).Output 'more than one PATH directory' 'after a switch'
}

Test 'checkhealth reports a configuration that changed after the last switch' {
    $root = New-TestMachine -WithoutRoleModules
    Assert-Success (Invoke-Vitra -Root $root -Arguments @('switch', '-Yes'))
    Set-TestFile (Join-Path $root 'machine\files\.vimrc') "set number`n"
    Assert-Failure (Invoke-Vitra -Root $root -Arguments @('checkhealth')) 'configuration changed since the last switch'
}

Test 'the machine wrapper runs the core from -OverrideCore and forwards arguments' {
    $root = New-TestMachine -WithoutRoleModules
    Copy-Item -LiteralPath (Join-Path $script:CoreRoot 'templates\machine\vitra.ps1') -Destination (Join-Path $root 'machine\vitra.ps1')
    $wrapper = Join-Path $root 'machine\vitra.ps1'
    $result = Invoke-TestScript -Root $root -Script $wrapper -Arguments @('upgrade', 'system', '-OverrideCore', $script:CoreRoot, '-Yes')
    Assert-Success $result
    Assert-Match $result.Log 'packages\.winget --suppress-initial-details --accept-configuration-agreements'
}

# Run a command in this process as for the real home, with a fake Herdr and a
# fake User PATH. $Store holds Path, Writes, Alternate and, for
# another XDG_CONFIG_HOME, ConfigHome.
function Invoke-TestRealHome {
    param([string]$Root, [hashtable]$Store, [string]$Command)

    foreach ($file in Get-ChildItem -LiteralPath (Join-Path $script:CoreRoot 'lib') -Filter '*.ps1') { . $file.FullName }

    function Test-VitraAlternateHome { return $Store.Alternate }

    function Get-VitraHomeRoot { return (Join-Path $Root 'home') }

    function Get-VitraConfigHomeState {
        $desired = Join-Path $Root 'home\.config'
        if ($Store['ConfigHome']) { return @{ State = 'different'; Desired = $desired; Effective = $Store['ConfigHome'] } }
        return @{ State = 'current'; Desired = $desired }
    }

    # checkhealth would report the variables of the live host too.
    function Get-VitraEnvironmentIssues { return , @() }

    function Get-VitraUserPath { return $Store.Path }

    function Set-VitraUserPath {
        param([string]$Value)
        $Store.Path = $Value
        $Store.Writes++
    }

    $variables = @{
        VITRA_STATE            = (Join-Path $Root 'state')
        VITRA_FAKE_LOG         = (Join-Path $Root 'log.txt')
        VITRA_TEST_ROOT        = $Root
        VITRA_FAKE_HERDR       = (Join-Path $Root 'plugins.json')
        # As in a shell that is older than the variable.
        XDG_CONFIG_HOME        = $null
        VITRA_FAKE_CONFIG_HOME = (Join-Path $Root 'home\.config')
        Path                   = (Join-Path $Root 'bin') + ';' + $env:Path
    }

    $saved = @{}

    foreach ($name in $variables.Keys) {
        $saved[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
        [Environment]::SetEnvironmentVariable($name, $variables[$name], 'Process')
    }

    try {
        $arguments = @{ CoreRoot = $script:CoreRoot; MachineRoot = (Join-Path $Root 'machine') }
        # Out-String would wrap the lines at the width of the console.
        $lines = [System.Collections.Generic.List[string]]::new()

        switch ($Command) {
            'plan' { Invoke-VitraPlan @arguments *>&1 | ForEach-Object { $lines.Add([string]$_) } }
            'switch' { Invoke-VitraSwitch @arguments -Yes *>&1 | ForEach-Object { $lines.Add([string]$_) } }
            'checkhealth' { Invoke-VitraCheckhealth @arguments *>&1 | ForEach-Object { $lines.Add([string]$_) } }
        }

        return ($lines -join "`n")
    } finally {
        foreach ($name in $saved.Keys) { [Environment]::SetEnvironmentVariable($name, $saved[$name], 'Process') }
    }
}

function New-TestHerdrMachine {
    $root = New-TestMachine -WithoutRoleModules
    Set-TestFile (Join-Path $root 'home\.config\herdr-compose\herdr-plugin.toml') "id = `"herdr-compose`"`n`n[[actions]]`nid = `"dev`"`n"
    Set-TestFile (Join-Path $root 'plugins.json') '{"result":{"plugins":[]}}'

    # The fake keeps the state of the plugin, as the registry of Herdr does.
    $herdr = @(
        '@echo off'
        'echo herdr %*>>"%VITRA_FAKE_LOG%"'
        'if not "%XDG_CONFIG_HOME%"=="%VITRA_FAKE_CONFIG_HOME%" exit /b 9'
        'if "%2"=="list" type "%VITRA_FAKE_HERDR%"'
        'if not "%2"=="link" exit /b 0'
        'set "VITRA_ENABLED=true"'
        'if "%4"=="--disabled" set "VITRA_ENABLED=false"'
        'echo {"result":{"plugins":[{"plugin_id":"herdr-compose","enabled":%VITRA_ENABLED%}]}}>"%VITRA_FAKE_HERDR%"'
        'exit /b 0'
    )

    [System.IO.File]::WriteAllText((Join-Path $root 'bin\herdr.cmd'), ($herdr -join "`r`n") + "`r`n")
    return $root
}

Test 'switch adds the User PATH entry one time and links the Herdr plugin' {
    $root = New-TestHerdrMachine
    $bin = Join-Path $root 'home\.local\bin'
    $store = @{ Path = '%USERPROFILE%\tools;C:\Other;'; Writes = 0; Alternate = $false }

    $plan = Invoke-TestRealHome -Root $root -Store $store -Command 'plan'
    Assert-Match $plan ('(?m)^' + [regex]::Escape("+ User PATH entry '$bin'"))
    Assert-Match $plan '(?m)^\+ Herdr has no plugin HerdrCompose; switch links'
    $health = Invoke-TestRealHome -Root $root -Store $store -Command 'checkhealth'
    Assert-Match $health ([regex]::Escape("'$bin' is not on the User PATH"))
    Assert-Match $health 'Herdr has no plugin HerdrCompose'
    Assert-True ($store.Writes -eq 0) 'Plan changed the User PATH.'
    Assert-NoMatch (Read-TestText (Join-Path $root 'log.txt')) 'herdr plugin link' 'from plan'

    Invoke-TestRealHome -Root $root -Store $store -Command 'switch' | Out-Null
    Assert-True ($store.Path -ceq "%USERPROFILE%\tools;C:\Other;$bin") "The User PATH is '$($store.Path)'."
    Assert-Match (Read-TestText (Join-Path $root 'log.txt')) 'chezmoi apply[^\n]*\n(herdr plugin list[^\n]*\n)?herdr plugin link \S*herdr-compose --enabled'

    $plan = Invoke-TestRealHome -Root $root -Store $store -Command 'plan'
    Assert-NoMatch $plan 'User PATH entry|Herdr has no plugin' 'after a switch'
    $health = Invoke-TestRealHome -Root $root -Store $store -Command 'checkhealth'
    Assert-NoMatch $health 'is not on the User PATH|Herdr has no plugin' 'after a switch'
    Invoke-TestRealHome -Root $root -Store $store -Command 'switch' | Out-Null
    Assert-True ($store.Writes -eq 1) 'The second switch changed the User PATH.'
}

Test 'switch changes nothing when XDG_CONFIG_HOME has another value' {
    $root = New-TestHerdrMachine
    $store = @{ Path = ''; Writes = 0; Alternate = $false; ConfigHome = 'C:\Other' }
    Assert-Throws { Invoke-TestRealHome -Root $root -Store $store -Command 'switch' } "changed nothing[\s\S]*XDG_CONFIG_HOME is 'C:\\Other'"
    Assert-True (-not (Test-Path (Join-Path $root 'state\pending.json'))) 'A refused switch left the pending marker.'
    Assert-NoMatch (Read-TestText (Join-Path $root 'log.txt')) 'configure|apply'
}

Test 'switch finds its User PATH entry in each form that Windows accepts' {
    $root = New-TestHerdrMachine

    foreach ($entry in @('%VITRA_TEST_ROOT%\home\.local\bin', '"%VITRA_TEST_ROOT%/home/.LOCAL/bin/"')) {
        $store = @{ Path = "C:\Other;$entry"; Writes = 0; Alternate = $false }
        Invoke-TestRealHome -Root $root -Store $store -Command 'switch' | Out-Null
        Assert-True ($store.Writes -eq 0) "Switch repeated the entry '$entry'."
    }
}

Test 'plan continues when Herdr cannot list its plugins' {
    $root = New-TestHerdrMachine
    [System.IO.File]::WriteAllText((Join-Path $root 'bin\herdr.cmd'), "@exit /b 3`r`n")
    $plan = Invoke-TestRealHome -Root $root -Store @{ Path = ''; Writes = 0; Alternate = $false } -Command 'plan'
    Assert-Match $plan '(?m)^- The check of the Herdr plugin HerdrCompose failed: .*exit code 3'
    Assert-Match $plan '(?m)^Plan: \d+ changes?, \d+ unchanged\.$'
}

Test 'switch keeps a disabled Herdr plugin disabled' {
    $root = New-TestHerdrMachine
    Set-TestFile (Join-Path $root 'plugins.json') '{"result":{"plugins":[{"plugin_id":"other","enabled":true},{"plugin_id":"herdr-compose","enabled":false}]}}'
    $store = @{ Path = ''; Writes = 0; Alternate = $false }
    Invoke-TestRealHome -Root $root -Store $store -Command 'switch' | Out-Null
    Assert-Match (Read-TestText (Join-Path $root 'plugins.json')) '"enabled":false'
}

Test 'an alternate home changes neither the User PATH nor the Herdr registry' {
    $root = New-TestHerdrMachine
    $store = @{ Path = ''; Writes = 0; Alternate = $true }
    Assert-NoMatch (Invoke-TestRealHome -Root $root -Store $store -Command 'plan') 'User PATH entry|Herdr has no plugin'
    Invoke-TestRealHome -Root $root -Store $store -Command 'switch' | Out-Null
    Assert-True ($store.Writes -eq 0) 'The User PATH changed.'
    Assert-NoMatch (Read-TestText (Join-Path $root 'log.txt')) '(?m)^herdr '
}
