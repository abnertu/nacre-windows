# install.ps1 against a local GitHub stand-in, fake winget and temporary roots.

$script:InstallArchive = $null
$script:InstallRepo = 'abnertu/vitra'
$script:InstallRev = 'c' * 40

function New-InstallFixture {
    if (-not $script:InstallArchive) { $script:InstallArchive = New-TestCoreArchive }
    $root = New-TestRoot
    $repo = $script:InstallRepo

    $routes = @{
        "/repos/$repo/commits/main"                = "{`"sha`":`"$script:InstallRev`"}"
        "/$repo/archive/$script:InstallRev.tar.gz" = $script:InstallArchive.Bytes
        "/repos/$repo/commits/0.6.0"               = "{`"sha`":`"$('d' * 40)`"}"
        "/$repo/archive/$('d' * 40).tar.gz"        = $script:InstallArchive.Bytes
    }

    return @{ Root = $root; Checkout = (Join-Path $root 'home\.config\vitra'); Web = (Start-TestWeb $routes) }
}

function Invoke-Install {
    param($Fixture, [hashtable]$Environment = @{})
    $variables = @{ VITRA_YES = '1' }
    foreach ($key in $Fixture.Web.Environment.Keys) { $variables[$key] = $Fixture.Web.Environment[$key] }
    foreach ($key in $Environment.Keys) { $variables[$key] = $Environment[$key] }
    return (Invoke-TestScript -Root $Fixture.Root -Script (Join-Path $script:CoreRoot 'install.ps1') -Environment $variables)
}

function New-InstallMachineRepository {
    param([string]$Root, [string]$Wrapper, [string]$Layout = 'windows')
    $work = Join-Path $Root 'machine-work'
    $machine = $work
    if ($Layout) { $machine = Join-Path $work $Layout }
    Set-TestFile (Join-Path $machine 'machine.psd1') "@{`n    SchemaVersion = 1`n    Modules = @{ PSReadLine = `$false }`n}`n"
    Set-TestFile (Join-Path $machine 'vitra.ps1') $Wrapper
    Set-TestFile (Join-Path $work 'flake.nix') "{ }`n"

    foreach ($arguments in @(@('init', '-q'), @('add', '.'), @('-c', 'user.name=t', '-c', 'user.email=t@t', 'commit', '-qm', 'machine'))) {
        & git -C $work @arguments
        if ($LASTEXITCODE -ne 0) { throw "git $arguments failed." }
    }

    return $work
}

function Read-InstallLock {
    param([string]$Machine)
    return (ConvertFrom-Json ([IO.File]::ReadAllText((Join-Path $Machine 'vitra.lock.json'))))
}

$script:TemplateWrapper = [IO.File]::ReadAllText((Join-Path $script:CoreRoot 'templates\machine\vitra.ps1'))

Test 'install prints no user and no password of VITRA_REPO' {
    $fixture = New-InstallFixture

    try {
        # Nothing listens on port 1, so the clone fails and each message names the URL.
        $result = Invoke-Install $fixture @{ VITRA_REPO = 'https://fakeuser:fakesecret@127.0.0.1:1/machine.git' }
        Assert-ErrorMatch $result.Output 'git clone https://127\.0\.0\.1:1/machine\.git failed'
        Assert-NoMatch $result.Output 'fakeuser|fakesecret'
    } finally {
        Stop-TestWeb $fixture.Web
    }
}

Test 'install fails when the WinGet agreement is declined' {
    $fixture = New-InstallFixture

    try {
        $result = Invoke-Install $fixture @{ VITRA_FAKE_WINGET_EXIT = '-1978286069' }
        Assert-ErrorMatch $result.Output 'install: upgrade self failed'
        Assert-True ($result.ExitCode -eq 1) "install exits with $($result.ExitCode)."
        # Windows PowerShell printed the whole script with an error record.
        Assert-NoMatch $result.Output 'function Find-Machine' 'for the source of install.ps1'
        # Windows PowerShell prints the source of install.ps1 with the error, so
        # match the line with a path, which only a run prints.
        Assert-NoMatch $result.Output ('Vitra is ready in ' + [regex]::Escape($fixture.Root))
    } finally {
        Stop-TestWeb $fixture.Web
    }
}

Test 'install clones the machine repository' {
    foreach ($layout in @('windows', '')) {
        $fixture = New-InstallFixture

        try {
            $repository = New-InstallMachineRepository -Root $fixture.Root -Wrapper $script:TemplateWrapper -Layout $layout
            $result = Invoke-Install $fixture @{ VITRA_REPO = $repository }
            Assert-NoMatch $result.Output 'Write-Error|Exception'
            $machine = $fixture.Checkout
            if ($layout) { $machine = Join-Path $fixture.Checkout $layout }
            Assert-True (Test-Path -LiteralPath (Join-Path $fixture.Checkout '.git')) 'install did not clone.'
            Assert-True ((Read-InstallLock $machine).Core.Rev -eq $script:InstallRev) "install did not pin main in '$layout'."
            Assert-Match $result.Log 'winget configure -f'
        } finally {
            Stop-TestWeb $fixture.Web
        }
    }
}

Test 'install creates a machine from the template' {
    $fixture = New-InstallFixture

    try {
        $result = Invoke-Install $fixture
        Assert-Match $result.Output 'Creating a machine repository from the template'

        foreach ($name in @('machine.psd1', 'vitra.ps1', '.gitattributes', '.git')) {
            Assert-True (Test-Path -LiteralPath (Join-Path $fixture.Checkout $name)) "The new machine has no $name."
        }

        Assert-True ((Read-InstallLock $fixture.Checkout).Core.Rev -eq $script:InstallRev) 'install did not pin main.'
    } finally {
        Stop-TestWeb $fixture.Web
    }
}

Test 'install refuses before writing' {
    $cases = @(
        @{ Environment = @{ VITRA_FAKE_WINGET_VERSION = 'v1.10.3' }; Pattern = 'too old' }
        @{ Environment = @{ Path = '{bin};' + [Environment]::SystemDirectory }; Pattern = 'Git is missing' }
        @{ Occupied = $true; Environment = @{}; Pattern = 'is not empty and holds no machine\.psd1' }
    )

    foreach ($case in $cases) {
        $fixture = New-InstallFixture

        try {
            if ($case.ContainsKey('Occupied')) { Set-TestFile (Join-Path $fixture.Checkout 'notes.txt') "keep`n" }
            $environment = @{}
            foreach ($key in $case.Environment.Keys) { $environment[$key] = $case.Environment[$key].Replace('{bin}', (Join-Path $fixture.Root 'bin')) }
            $result = Invoke-Install $fixture $environment
            Assert-ErrorMatch $result.Output $case.Pattern

            if ($case.ContainsKey('Occupied')) {
                Assert-True (@(Get-ChildItem -LiteralPath $fixture.Checkout -Force).Count -eq 1) 'install wrote into an occupied checkout.'
            } else {
                Assert-True (-not (Test-Path -LiteralPath $fixture.Checkout)) 'install wrote a checkout.'
            }

            Assert-NoMatch $result.Log 'winget configure'
        } finally {
            Stop-TestWeb $fixture.Web
        }
    }
}

Test 'install upgrades an existing machine' {
    $old = "throw 'the machine wrapper ran'`n"

    $cases = @(
        @{ Yes = '1'; Ref = ''; Rev = $script:InstallRev }
        @{ Yes = ''; Ref = ''; Rev = $script:InstallRev }
        @{ Yes = '1'; Ref = '0.6.0'; Rev = ('d' * 40); Repo = 'git@example.invalid:other.git' }
    )

    foreach ($case in $cases) {
        $yes = $case.Yes
        $fixture = New-InstallFixture

        try {
            $machine = Join-Path $fixture.Checkout 'windows'
            Set-TestFile (Join-Path $machine 'machine.psd1') "@{`n    SchemaVersion = 1`n    Modules = @{ PSReadLine = `$false }`n}`n"
            Set-TestFile (Join-Path $machine 'vitra.ps1') $old
            $refField = ''
            if ($case.Ref) { $refField = ", `"Ref`": `"$($case.Ref)`"" }
            Set-TestFile (Join-Path $machine 'vitra.lock.json') "{ `"Core`": { `"Repo`": `"$script:InstallRepo`"$refField, `"Rev`": `"$('a' * 40)`", `"Sha256`": `"$('b' * 64)`" } }`n"
            $environment = @{ VITRA_YES = $yes }
            if ($case.ContainsKey('Repo')) { $environment['VITRA_REPO'] = $case.Repo }
            $result = Invoke-Install $fixture $environment
            Assert-NoMatch $result.Output 'the machine wrapper ran'
            $lock = Read-InstallLock $machine
            Assert-True ($lock.Core.Rev -eq $case.Rev) "install pinned $($lock.Core.Rev), expected $($case.Rev). Output:`n$($result.Output)"
            if ($case.Ref) { Assert-True ($lock.Core.Ref -eq $case.Ref) 'install changed the channel.' }
            if ($case.ContainsKey('Repo')) { Assert-ErrorMatch $result.Output 'not VITRA_REPO' }
            Assert-Match $result.Log 'winget export -o'

            if ($yes) {
                Assert-Match $result.Log 'winget configure -f'
            } else {
                Assert-NoMatch $result.Log 'winget configure -f'
            }
        } finally {
            Stop-TestWeb $fixture.Web
        }
    }
}

Test 'install warns about an outdated wrapper' {
    $cases = @(
        @{ Wrapper = "# an older wrapper`n"; Warns = $true }
        @{ Wrapper = $script:TemplateWrapper.Replace("`n", "`r`n"); Warns = $false }
    )

    foreach ($case in $cases) {
        $fixture = New-InstallFixture

        try {
            $machine = $fixture.Checkout
            Set-TestFile (Join-Path $machine 'machine.psd1') "@{`n    SchemaVersion = 1`n    Modules = @{ PSReadLine = `$false }`n}`n"
            [IO.File]::WriteAllText((Join-Path $machine 'vitra.ps1'), $case.Wrapper)
            $result = Invoke-Install $fixture
            $flat = ($result.Output -replace '(?m)^\s*\|', '') -replace '\s+', ''
            Assert-True (($flat -match 'differsfromthetemplate') -eq $case.Warns) "Warning shown: $(-not $case.Warns). Output:`n$($result.Output)"
            Assert-True ([IO.File]::ReadAllText((Join-Path $machine 'vitra.ps1')) -eq $case.Wrapper) 'install changed the machine wrapper.'
        } finally {
            Stop-TestWeb $fixture.Web
        }
    }
}

Test 'install keeps the session of Invoke-Expression' {
    $fixture = New-InstallFixture

    try {
        $driver = Join-Path $fixture.Root 'driver.ps1'
        $installer = Join-Path $script:CoreRoot 'install.ps1'

        $lines = @(
            'Set-StrictMode -Off'
            "`$ErrorActionPreference = 'Continue'"
            "try { Invoke-Expression ([IO.File]::ReadAllText('$installer')) } catch { [Console]::Error.WriteLine(`$_.Exception.Message) }"
            'Write-Output "after preference=$ErrorActionPreference undefined=$($null -eq $notDefinedAnywhere)"'
        )

        Set-TestFile $driver ($lines -join "`n")
        $environment = @{ VITRA_FAKE_WINGET_VERSION = 'v1.0.0' }
        foreach ($key in $fixture.Web.Environment.Keys) { $environment[$key] = $fixture.Web.Environment[$key] }
        $result = Invoke-TestScript -Root $fixture.Root -Script $driver -Environment $environment
        Assert-ErrorMatch $result.Output 'install: WinGet v1\.0\.0 is too old'
        Assert-NoMatch $result.Output 'function Find-Machine' 'for the source of install.ps1'
        Assert-Match $result.Output 'after preference=Continue undefined=True'

        # As a provisioning script runs it: the process reports the failure.
        $lines = @(
            "`$ErrorActionPreference = 'Continue'"
            "& (Get-Process -Id `$PID).Path -NoProfile -NonInteractive -Command `"Invoke-Expression ([IO.File]::ReadAllText('$installer'))`""
            'exit $LASTEXITCODE'
        )

        Set-TestFile $driver ($lines -join "`n")
        $result = Invoke-TestScript -Root $fixture.Root -Script $driver -Environment $environment
        Assert-True ($result.ExitCode -eq 1) "The process of iex exits with $($result.ExitCode)."
        Assert-ErrorMatch $result.Output 'install: WinGet v1\.0\.0 is too old'
        Assert-NoMatch $result.Output 'function Find-Machine' 'for the source of install.ps1'
    } finally {
        Stop-TestWeb $fixture.Web
    }
}
