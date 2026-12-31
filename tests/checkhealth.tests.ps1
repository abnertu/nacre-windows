# Environment checks take the variables as input, so they run without the
# live registry.

. (Join-Path $script:CoreRoot 'lib\common.ps1')
. (Join-Path $script:CoreRoot 'lib\checkhealth.ps1')
. (Join-Path $script:CoreRoot 'lib\wsl.ps1')

Test 'environment checks report missing, repeated, empty and shadowed variables' {
    $exists = { param($Path) $Path -notlike '*missing*' }
    $machine = @{ Path = 'C:\Tools;C:\missing\bin'; PNPM_HOME = ''; TEMP = 'C:\T'; JAVA_HOME = 'C:\J' }
    $user = @{ Path = 'C:/tools/;C:\Other'; TEMP = 'C:\U'; JAVA_HOME = 'C:\K' }
    $issues = (Get-VitraEnvironmentIssues -MachineVariables $machine -UserVariables $user -TestDirectory $exists) -join "`n"
    Assert-Match $issues 'Machine PATH entry does not exist: C:\\missing\\bin'
    Assert-Match $issues 'User PATH repeats a Machine PATH entry: C:/tools/'
    Assert-Match $issues "Machine variable 'PNPM_HOME' has an empty value"
    Assert-Match $issues "'JAVA_HOME' is defined in both Machine and User scopes"
    Assert-NoMatch $issues "'TEMP' is defined in both" 'for a name that Windows sets in both scopes'
    Assert-NoMatch $issues 'C:\\Other' 'for a healthy entry'
}

Test 'checkhealth checks the default path of installed editions with managed modules' {
    & {
        $script:VitraModuleEditionFolders = @{ Core = 'PowerShell'; Desktop = 'WindowsPowerShell' }

        function Test-VitraAlternateHome { return $alternate }

        function Get-VitraDocumentsDirectory { return 'C:\Documents' }

        function Get-VitraPolicyExecutable { param($Edition) return $Edition }

        function Get-VitraDefaultModulePath {
            param($Executable)
            if ($Executable -eq 'Desktop') { return 'c:/documents/WindowsPowerShell/Modules/;C:\Other' }
            return 'C:\Other'
        }

        $alternate = $false
        $build = @{ Modules = @{ Fixture = @{ Editions = @('Desktop', 'Core') } } }
        $issues = @(Get-VitraModulePathIssues -Build $build -Documents 'C:\Documents')
        Assert-True ($issues.Count -eq 1) 'Expected one missing module root.'
        Assert-Match ($issues -join '') 'PowerShell Core default PSModulePath does not include'
        $alternate = $true
        Assert-True (@(Get-VitraModulePathIssues -Build $build -Documents 'C:\Documents').Count -eq 0) 'The alternate home probed the live editions.'
    }
}

# A machine after a complete switch, on a host that passes each check.
function New-TestHealthyMachine {
    $root = New-TestMachine -WithoutRoleModules -Settings "    Checkhealth = @{ Commands = @{ git = `$false; chezmoi = `$false; nvim = `$false; node = `$false; pwsh = `$false } }"
    $environment = @{ VITRA_FAKE_WINGET_EXPORT = (New-TestInstalledExport $root) }
    Assert-Success (Invoke-Vitra -Root $root -Arguments @('switch', '-Yes') -Environment $environment)
    return @{ Root = $root; Environment = $environment }
}

Test 'checkhealth prints only ok lines for a healthy machine and exits 0' {
    $machine = New-TestHealthyMachine
    $result = Invoke-Vitra -Root $machine.Root -Arguments @('checkhealth') -Environment $machine.Environment
    Assert-Success $result
    $lines = @($result.Output -split "`r?`n" | Where-Object { $_.Trim() })
    Assert-True ($lines.Count -ge 11) "Expected one line for each check. Output:`n$($result.Output)"
    foreach ($line in $lines) { Assert-Match $line '^ok    [a-z]+ +\S' }
}

Test 'checkhealth prints a warn line for a problem and exits 1' {
    $machine = New-TestHealthyMachine
    Set-TestFile (Join-Path $machine.Root 'machine\files\.vimrc') "set number`n"
    $result = Invoke-Vitra -Root $machine.Root -Arguments @('checkhealth') -Environment $machine.Environment
    Assert-True ($result.ExitCode -eq 1) "Exit code $($result.ExitCode)."
    Assert-Match $result.Output '(?m)^warn  switch +The configuration changed since the last switch'
    Assert-Match $result.Output '(?m)^ok    packages '
}

Test 'the old names of checkhealth fail with the new name' {
    $root = New-TestMachine
    Assert-Failure (Invoke-Vitra -Root $root -Arguments @('doctor')) "'doctor' was renamed to 'checkhealth'"
    $root = New-TestMachine -Settings "    Doctor = @{ Commands = @{ git = `$true } }"
    Assert-Failure (Invoke-Vitra -Root $root -Arguments @('build')) 'Doctor was renamed to Checkhealth'
}

Test 'the WSL check reports a host that is not ready, only for a package that needs WSL' {
    $config = @{ Packages = @{ 'RedHat.Podman' = @{ Enable = $true }; 'Git.Git' = @{ Enable = $true } } }
    $ready = @{ Version = '2.6.1.0'; Program = $true; Platform = 'enabled' }
    $line = { param($State, $Provider = 'wsl') @(Get-VitraWslFinding -Config $config -Provider $Provider -State $State | ForEach-Object { "$($_.State) $($_.Text)" }) -join "`n" }

    Assert-Match (& $line $ready) '^ok WSL 2\.6\.1\.0 and the Virtual Machine Platform are ready for RedHat\.Podman$'
    Assert-Match (& $line @{ Version = ''; Program = $false; Platform = 'unknown' }) '^warn .*WSL is not installed.*wsl --install --no-distribution'
    Assert-Match (& $line @{ Version = '2.6.1.0'; Program = $false; Platform = 'enabled' }) '^warn .*WSL is not installed' 'for a record without the program'
    Assert-Match (& $line @{ Version = '2.4.13.0'; Program = $true; Platform = 'enabled' }) '^warn .*needs WSL 2\.5\.1 or later, and this is 2\.4\.13\.0\. Run: wsl --update$'
    Assert-Match (& $line @{ Version = '2.6.1.0'; Program = $true; Platform = 'disabled' }) '^warn .*Virtual Machine Platform of Windows, which is off'
    Assert-Match (& $line @{ Version = '2.6.1.0'; Program = $true; Platform = 'unknown' }) '^note ' 'for a state that Windows did not tell'
    # A host with another provider needs no WSL, so a missing WSL is no finding.
    Assert-Match (& $line @{ Version = ''; Program = $false; Platform = 'disabled' } 'hyperv') "^ok .*provider 'hyperv'"

    $config['Packages']['RedHat.Podman']['Enable'] = $false
    Assert-True (-not (& $line @{ Version = ''; Program = $false; Platform = 'disabled' })) 'A host without such a package has a WSL line.'
}

Test 'the Podman provider comes from the variable, then from the last file that names one' {
    $root = New-TestRoot
    $first = Join-Path $root 'containers.conf'
    $second = Join-Path $root '99-provider.conf'
    Set-TestFile $first "[engine]`nprovider = 'other'`n[machine]`ncpus = 2`n"
    Assert-True ((Get-VitraPodmanProvider -Variable '' -Files @($first, (Join-Path $root 'absent.conf'))) -eq 'wsl') 'The default is not wsl.'
    Set-TestFile $second "[machine]`n  provider = `"HyperV`"`n"
    Assert-True ((Get-VitraPodmanProvider -Variable '' -Files @($first, $second)) -eq 'hyperv') 'The file did not set the provider.'
    Assert-True ((Get-VitraPodmanProvider -Variable 'wsl' -Files @($first, $second)) -eq 'wsl') 'The variable did not win.'
}
