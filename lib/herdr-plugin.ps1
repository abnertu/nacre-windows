# Herdr plugins: a source with HerdrPlugin is linked into the Herdr registry.
Set-StrictMode -Version Latest

# The sources to link: Name -> plugin directory.
function Get-VitraHerdrPlugins {
    param($Build)
    $plugins = @{}
    # Herdr keeps its registry in the real home, not in an alternate one.
    if (Test-VitraAlternateHome) { return $plugins }

    foreach ($name in $Build.Targets.Keys) {
        $source = $Build.Config['Sources'][$name]

        if ($source.ContainsKey('HerdrPlugin') -and $source['HerdrPlugin']) {
            $plugins[$name] = Join-Path (Get-VitraHomeRoot) ($Build.Targets[$name] -replace '/', '\')
        }
    }

    return $plugins
}

# Herdr finds its registry through XDG_CONFIG_HOME. A shell that is older than
# the User variable does not have it.
function Invoke-VitraHerdr {
    param([System.Collections.IDictionary]$Config, [string[]]$Arguments)
    $saved = $env:XDG_CONFIG_HOME
    $env:XDG_CONFIG_HOME = (Get-VitraConfigHomeState $Config).Desired

    try {
        Invoke-VitraNative -Command 'herdr' -Arguments $Arguments
    } finally {
        $env:XDG_CONFIG_HOME = $saved
    }
}

# 'enabled', 'disabled', or 'missing' while Herdr or the plugin is absent.
function Get-VitraHerdrPluginState {
    param([System.Collections.IDictionary]$Config, [string]$Directory)
    $manifest = Join-Path $Directory 'herdr-plugin.toml'
    if (-not (Test-Path -LiteralPath $manifest) -or -not (Test-VitraCommand 'herdr')) { return 'missing' }
    # The keys of a TOML file come before its tables, so the first id is the plugin's.
    $id = [regex]::Match((Read-VitraTextForReplace $manifest), '(?m)^id\s*=\s*"([^"]+)"').Groups[1].Value
    $output = (Invoke-VitraHerdr -Config $Config -Arguments @('plugin', 'list', '--json')) -join "`n"

    foreach ($plugin in (ConvertFrom-Json $output).result.plugins) {
        if ($plugin.plugin_id -ceq $id) {
            if ($plugin.enabled) { return 'enabled' }
            return 'disabled'
        }
    }

    return 'missing'
}

# One plan line for each plugin, as @{ Kind; Text }, for plan and checkhealth.
function Get-VitraHerdrPluginDrift {
    param($Build)
    $plugins = Get-VitraHerdrPlugins $Build

    foreach ($name in (Get-VitraSortedKeys $plugins)) {
        try {
            $state = Get-VitraHerdrPluginState -Config $Build.Config -Directory $plugins[$name]

            if ($state -eq 'missing') {
                @{ Kind = '+'; Text = "Herdr has no plugin $name; switch links '$($plugins[$name])'." }
            } else {
                @{ Kind = '='; Text = "Herdr plugin $name" }
            }
        } catch {
            @{ Kind = '-'; Text = "The check of the Herdr plugin $name failed: $($_.Exception.Message)" }
        }
    }
}

# Herdr keeps a copy of the manifest, so each switch links again. A plain link
# also enables the plugin, against the operator's choice.
function Set-VitraHerdrPlugins {
    param($Build)
    $plugins = Get-VitraHerdrPlugins $Build
    if ($plugins.Count -eq 0) { return }

    if (-not (Test-VitraCommand 'herdr')) {
        throw 'herdr is not on PATH after the package stage. Open a new terminal, then switch again.'
    }

    foreach ($name in (Get-VitraSortedKeys $plugins)) {
        $directory = $plugins[$name]

        if (-not (Test-Path -LiteralPath $directory)) {
            Write-Warning "$name`: '$directory' does not exist, so Herdr has no such plugin. Apply the home files, then switch again."
            continue
        }

        $state = Get-VitraHerdrPluginState -Config $Build.Config -Directory $directory
        $option = '--enabled'
        if ($state -eq 'disabled') { $option = '--disabled' }
        Invoke-VitraHerdr -Config $Build.Config -Arguments @('plugin', 'link', $directory, $option) | Out-Null
        if ($state -eq 'missing') { Write-VitraLine -Text 'Linked' -Style Good -Rest " Herdr plugin $name`: $directory" }
    }
}
