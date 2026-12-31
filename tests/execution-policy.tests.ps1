# Isolate the host probe and policy writer from persistent Windows policy.
. (Join-Path $script:CoreRoot 'lib\common.ps1')
. (Join-Path $script:CoreRoot 'lib\output.ps1')
. (Join-Path $script:CoreRoot 'lib\execution-policy.ps1')

function Invoke-TestPolicyDecision {
    param([hashtable]$Policies, [string]$Default = 'Restricted', [switch]$Apply)
    $writes = [System.Collections.Generic.List[string]]::new()

    function Get-ExecutionPolicy {
        param([string]$Scope)

        if ($Scope) {
            if ($Policies.ContainsKey($Scope)) { return $Policies[$Scope] }
            return 'Undefined'
        }

        foreach ($name in @('MachinePolicy', 'UserPolicy', 'CurrentUser', 'LocalMachine')) {
            if ($Policies.ContainsKey($name)) { return $Policies[$name] }
        }

        return $Default
    }

    function Set-ExecutionPolicy {
        param([string]$Scope, [string]$ExecutionPolicy, [switch]$Force)
        $writes.Add("$Scope $ExecutionPolicy $Force")
        $Policies[$Scope] = $ExecutionPolicy
    }

    return @{ Status = (& $script:VitraExecutionPolicyProbe -Apply:$Apply); Writes = $writes }
}

Test 'only an effectively Restricted policy requests CurrentUser RemoteSigned' {
    $cases = @(
        @{ Policy = @{}; Default = 'Restricted'; Expected = 'Change' }
        @{ Policy = @{}; Default = 'RemoteSigned'; Expected = 'Current' }
        @{ Policy = @{ LocalMachine = 'Restricted'; CurrentUser = 'AllSigned' }; Default = 'Restricted'; Expected = 'Current' }
        @{ Policy = @{ LocalMachine = 'AllSigned'; CurrentUser = 'Restricted' }; Default = 'RemoteSigned'; Expected = 'Change' }
        @{ Policy = @{ UserPolicy = 'RemoteSigned'; CurrentUser = 'Restricted' }; Default = 'Restricted'; Expected = 'Current' }
        @{ Policy = @{ MachinePolicy = 'AllSigned'; UserPolicy = 'Restricted' }; Default = 'Restricted'; Expected = 'Current' }
        @{ Policy = @{ MachinePolicy = 'Restricted'; UserPolicy = 'Restricted' }; Default = 'RemoteSigned'; Expected = 'MachinePolicy' }
        @{ Policy = @{ UserPolicy = 'Restricted'; CurrentUser = 'RemoteSigned' }; Default = 'RemoteSigned'; Expected = 'UserPolicy' }
    )

    foreach ($case in $cases) {
        $result = Invoke-TestPolicyDecision -Policies $case.Policy -Default $case.Default
        Assert-True ($result.Status -ceq $case.Expected) "Expected $($case.Expected), got $($result.Status)."
        Assert-True ($result.Writes.Count -eq 0) 'The read-only probe wrote a policy.'
    }

    $result = Invoke-TestPolicyDecision -Policies @{ LocalMachine = 'Restricted' } -Apply
    Assert-True ($result.Status -eq 'Changed') 'The policy write was skipped.'
    Assert-True ($result.Writes.Count -eq 1 -and $result.Writes[0] -ceq 'CurrentUser RemoteSigned True') 'The write did not target CurrentUser RemoteSigned.'
    $result = Invoke-TestPolicyDecision -Policies @{ MachinePolicy = 'Restricted' } -Apply
    Assert-True ($result.Status -eq 'MachinePolicy' -and $result.Writes.Count -eq 0) 'The writer acted under a blocker.'
}

Test 'the policy stage checks blockers in every affected edition before writing' {
    $build = @{ Modules = @{ Foo = @{ Editions = @('Core', 'Desktop') } } }
    $writes = [System.Collections.Generic.List[string]]::new()
    $policies = @{ Core = 'UserPolicy'; Desktop = 'Change' }

    function Test-VitraAlternateHome { return $false }

    function Get-VitraPolicyExecutable { param($Edition) return "$Edition.exe" }

    function Invoke-VitraPolicyProbe {
        param($Edition, $Executable, [switch]$Apply)
        Assert-True ($Executable -eq "$Edition.exe") 'The edition used the wrong executable.'

        if ($Apply) {
            $writes.Add($Edition)
            return 'Changed'
        }

        return $policies[$Edition]
    }

    Assert-Throws { Set-VitraModulePolicies $build } 'Core Group Policy \(UserPolicy\) is Restricted'
    Assert-True ($writes.Count -eq 0) 'The stage changed one edition before checking the other.'
    $policies.Core = 'Current'
    Set-VitraModulePolicies $build
    Assert-True ($writes.Count -eq 1 -and $writes[0] -ceq 'Desktop') 'The stage changed an unaffected edition.'
}

Test 'the policy stage skips alternate homes and artifacts with no modules' {
    $alternate = $true

    function Test-VitraAlternateHome { return $alternate }

    function Get-VitraPolicyExecutable { throw 'The stage probed a host.' }

    Set-VitraModulePolicies @{ Modules = @{ Foo = @{ Editions = @('Core') } } }
    $alternate = $false
    Set-VitraModulePolicies @{ Modules = @{} }
}

Test 'the native probe distinguishes a preview from a write' {
    $original = $script:VitraExecutionPolicyProbe

    $script:VitraExecutionPolicyProbe = {
        param([switch]$Apply)
        if ($Apply) { return 'Changed' }
        return 'Change'
    }

    try {
        $preview = Invoke-VitraPolicyProbe -Edition $PSEdition -Executable $script:Shell
        $write = Invoke-VitraPolicyProbe -Edition $PSEdition -Executable $script:Shell -Apply
        Assert-True ($preview -ceq 'Change' -and $write -ceq 'Changed') 'The child host did not receive the requested probe mode.'
    } finally {
        $script:VitraExecutionPolicyProbe = $original
    }
}

Test 'plan and checkhealth report policy changes and switch stops at a policy blocker' {
    foreach ($file in Get-ChildItem -LiteralPath (Join-Path $script:CoreRoot 'lib') -Filter '*.ps1') { . $file.FullName }
    $root = New-TestRoot
    $messages = [System.Collections.Generic.List[string]]::new()
    $proposed = 'Switch sets the PowerShell Desktop CurrentUser execution policy to RemoteSigned.'
    $blocker = Get-VitraPolicyBlocker -Edition Core -Scope UserPolicy

    function Invoke-VitraBuild {
        return @{ Path = $root; Id = 'test'; Links = @{}; Archives = @{}; Tools = @{}; Receipt = @{ Files = @() }; Config = @{ Checkhealth = @{ Commands = @{} } } }
    }

    function Get-VitraModuleState { return @{ Blocking = @(); Warnings = @(); Installs = @(); Current = @(); Documents = $null } }

    function Get-VitraSourceIssues { return , @() }

    function Get-VitraConfigHomeState { return @{ State = 'alternate'; Desired = $root } }

    function Get-VitraUserPathAddition { return $null }

    function Get-VitraHerdrPluginDrift { return @() }

    function Test-VitraAlternateHome { return $true }

    function Get-VitraStateRoot { return $root }

    function Get-VitraEnvironmentIssues { return , @() }

    function Test-VitraCommand { return $false }

    function Invoke-VitraNative { $script:VitraExitCode = 0 }

    function Get-VitraPackageDrift { return @{ Changes = @(); Failure = $null } }

    function Write-Host { param($Message, $ForegroundColor, [switch]$NoNewline) $messages.Add($Message) }

    function Write-Warning { param($Message) $messages.Add($Message) }

    function Set-VitraModulePolicies { throw 'Unexpected policy write.' }

    function Invoke-VitraDeployment { throw 'Deployment started before policy preflight finished.' }

    function Get-VitraModulePolicyChanges {
        @{ Blocking = $false; Message = $proposed }
        @{ Blocking = $true; Message = $blocker }
    }

    Invoke-VitraPlan -CoreRoot $root -MachineRoot $root
    Assert-True ($messages.Contains("~ $proposed")) 'Plan omitted the proposed policy change.'
    Assert-True ($messages.Contains("! $blocker")) 'Plan omitted the policy blocker.'
    $messages.Clear()
    Assert-True (Invoke-VitraCheckhealth -CoreRoot $root -MachineRoot $root) 'checkhealth found no problem.'
    foreach ($message in $proposed, $blocker) { Assert-Match ($messages -join "`n") ([regex]::Escape($message)) }
    Assert-Throws { Invoke-VitraSwitch -CoreRoot $root -MachineRoot $root } '(?s)Switch changed nothing:.*Core Group Policy'
}
