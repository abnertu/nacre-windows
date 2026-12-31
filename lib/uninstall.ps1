# uninstall: stop managing this host. It deletes only the state of
# Vitra, so each program and each configuration still works.
Set-StrictMode -Version Latest

# What Vitra writes to its state directory. The machine wrapper caches
# the core there before each command, so the core alone is no deployment.
$script:VitraStateNames = @('builds', 'generations', 'changes', 'chezmoi-cache', 'chezmoistate.boltdb', 'current.json', 'current.json.tmp', 'pending.json', 'pending.json.tmp', 'withdrawn.json', 'withdrawn.json.tmp', 'taken.json', 'taken.json.tmp', 'packages.winget')

function Invoke-VitraUninstall {
    param([switch]$Yes)

    if ($Yes) {
        Invoke-VitraLocked -MutexKind 'state' -MutexPath (Get-VitraStateRoot) -MutexBody { Remove-VitraState -Yes }
    } else {
        Remove-VitraState
    }
}

# Show what goes and what stays. With -Yes, delete the state.
function Remove-VitraState {
    param([switch]$Yes)
    $state = Get-VitraStateRoot
    $managed = @($script:VitraStateNames | Where-Object { Test-Path -LiteralPath (Join-Path $state $_) })

    if ($managed.Count -eq 0) {
        Write-VitraLine -Text 'Vitra manages nothing on this host.'
        if (-not $Yes) { return }
    } else {
        $goes = @($managed + 'core' | Where-Object { Test-Path -LiteralPath (Join-Path $state $_) })
        Write-VitraLine -Text "Goes from '$state':" -Style Heading -Rest " $($goes -join ', ')"
        Write-VitraLine -Text 'Stays, with the way to remove it:' -Style Heading
        $homeRoot = Get-VitraHomeRoot

        $kept = [ordered]@{
            'Packages'          = 'winget uninstall --id <id>. First run vitra packages for the list.'
            'Module versions'   = 'delete the version directory, and each <version>.tmp-* directory, in Documents\PowerShell\Modules or Documents\WindowsPowerShell\Modules.'
            'Home files'        = "delete them in '$homeRoot', also the tools in .local\bin and the source directories, such as .config\nvim."
            'Development links' = 'cmd /c rmdir <link>. This keeps the worktree.'
            'Herdr plugins'     = 'herdr plugin unlink <plugin>.'
            'XDG_CONFIG_HOME'   = "[Environment]::SetEnvironmentVariable('XDG_CONFIG_HOME', [NullString]::Value, 'User'). Neovim then reads another directory."
            'User PATH'         = "remove '$(Join-Path $homeRoot '.local\bin')' in the environment settings of Windows. Other programs can use it too."
            'Execution policy'  = 'Set-ExecutionPolicy Undefined -Scope CurrentUser, in each PowerShell edition.'
        }

        if (Test-Path -LiteralPath (Join-Path $state 'originals')) { $kept['Originals'] = "delete '$(Join-Path $state 'originals')'. It holds the copies of the home files that a switch replaced." }
        foreach ($name in $kept.Keys) { Write-VitraLine -Text ('  {0,-18} {1}' -f $name, $kept[$name]) }

        if (-not $Yes) {
            Write-VitraLine -Text 'Nothing changed.' -Style Attention -Rest ' To delete the state, run: vitra uninstall -Yes'
            return
        }
    }

    foreach ($name in $managed + 'core') {
        $path = Join-Path $state $name
        if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Recurse -Force }
    }

    if ((Test-Path -LiteralPath $state) -and -not (Get-ChildItem -LiteralPath $state -Force)) { Remove-Item -LiteralPath $state -Force }
    if ($managed.Count -gt 0) { Write-VitraLine -Text 'Vitra no longer manages this host.' -Style Good -Rest ' vitra switch deploys it again.' }
}
