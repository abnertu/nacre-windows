# uninstall: stop managing this host. It deletes only the state of
# nacre-windows, so each program and each configuration still works.
Set-StrictMode -Version Latest

# What nacre-windows writes to its state directory. The machine wrapper caches
# the core there before each command, so the core alone is no deployment.
$script:NwStateNames = @('builds', 'generations', 'changes', 'chezmoi-cache', 'chezmoistate.boltdb', 'current.json', 'current.json.tmp', 'pending.json', 'pending.json.tmp', 'packages.winget')

function Invoke-NwUninstall {
    param([switch]$Yes)

    if ($Yes) {
        Invoke-NwLocked -MutexKind 'state' -MutexPath (Get-NwStateRoot) -MutexBody { Remove-NwState -Yes }
    } else {
        Remove-NwState
    }
}

# Show what goes and what stays. With -Yes, delete the state.
function Remove-NwState {
    param([switch]$Yes)
    $state = Get-NwStateRoot
    $managed = @($script:NwStateNames | Where-Object { Test-Path -LiteralPath (Join-Path $state $_) })

    if ($managed.Count -eq 0) {
        Write-Host 'nacre-windows manages nothing on this host.'
        if (-not $Yes) { return }
    } else {
        $goes = @($managed + 'core' | Where-Object { Test-Path -LiteralPath (Join-Path $state $_) })
        Write-Host "Goes from '$state': $($goes -join ', ')" -ForegroundColor Cyan
        Write-Host 'Stays, with the way to remove it:' -ForegroundColor Cyan
        $homeRoot = Get-NwHomeRoot

        $kept = [ordered]@{
            'Packages'          = 'winget uninstall --id <id>. First run nacre packages for the list.'
            'Module versions'   = 'delete the version directory, and each <version>.tmp-* directory, in Documents\PowerShell\Modules or Documents\WindowsPowerShell\Modules.'
            'Home files'        = "delete them in '$homeRoot', also the tools in .local\bin and the source directories, such as .config\nvim."
            'Development links' = 'cmd /c rmdir <link>. This keeps the worktree.'
            'Herdr plugins'     = 'herdr plugin unlink <plugin>.'
            'XDG_CONFIG_HOME'   = "[Environment]::SetEnvironmentVariable('XDG_CONFIG_HOME', [NullString]::Value, 'User'). Neovim then reads another directory."
            'User PATH'         = "remove '$(Join-Path $homeRoot '.local\bin')' in the environment settings of Windows. Other programs can use it too."
            'Execution policy'  = 'Set-ExecutionPolicy Undefined -Scope CurrentUser, in each PowerShell edition.'
        }

        foreach ($name in $kept.Keys) { Write-Host ('  {0,-18} {1}' -f $name, $kept[$name]) }

        if (-not $Yes) {
            Write-Host 'Nothing changed. To delete the state, run: nacre uninstall -Yes'
            return
        }
    }

    foreach ($name in $managed + 'core') {
        $path = Join-Path $state $name
        if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Recurse -Force }
    }

    if ((Test-Path -LiteralPath $state) -and -not (Get-ChildItem -LiteralPath $state -Force)) { Remove-Item -LiteralPath $state -Force }
    if ($managed.Count -gt 0) { Write-Host 'nacre-windows no longer manages this host. nacre switch deploys it again.' }
}
