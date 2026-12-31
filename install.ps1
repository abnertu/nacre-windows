# Install or upgrade Vitra. Run the copy on main:
#   irm https://raw.githubusercontent.com/abnertu/vitra/main/install.ps1 | iex
#
# Without a machine repository, it clones VITRA_REPO into the checkout, or
# creates one from the template on main. Then it runs the template wrapper:
# upgrade self for that machine, which pins the newest core on the machine's
# channel, plans, asks and switches.
#
# Environment:
#   VITRA_REPO  machine repository to clone into a new checkout
#   VITRA_DIR   checkout; default ~/.config/vitra. The machine is the
#               checkout or its windows/ subdirectory.
#   VITRA_YES   1: switch without a question
#
# Everything runs in one script block, so `iex` leaves the caller's session,
# preferences and strict mode as they were.

& {
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    # PowerShell's own progress bars for the downloads leave broken lines.
    $ProgressPreference = 'SilentlyContinue'

    function Find-Machine {
        param([string]$Checkout)

        foreach ($root in @($Checkout, (Join-Path $Checkout 'windows'))) {
            if (Test-Path -LiteralPath (Join-Path $root 'machine.psd1')) { return $root }
        }

        return $null
    }

    # A URL without its user and password, for a message.
    function Hide-Credentials {
        param([string]$Url)
        return ($Url -replace '^([A-Za-z][A-Za-z0-9+.-]*://)[^/@]*@', '$1')
    }

    function Invoke-GitHubJson {
        param([string]$Api, [string]$Path)
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $headers = @{ Accept = 'application/vnd.github+json'; 'User-Agent' = 'vitra' }
        $content = (Invoke-WebRequest -UseBasicParsing -Uri "$Api/$Path" -Headers $headers).Content
        if ($content -is [byte[]]) { $content = [Text.Encoding]::UTF8.GetString($content) }
        return (ConvertFrom-Json ([string]$content))
    }

    $temporary = $null
    $failure = ''

    try {
        $repo = 'abnertu/vitra'
        $api = 'https://api.github.com'
        if ($env:VITRA_GITHUB_API) { $api = $env:VITRA_GITHUB_API.TrimEnd('/') }
        $archiveBase = 'https://github.com'
        if ($env:VITRA_GITHUB_ARCHIVE) { $archiveBase = $env:VITRA_GITHUB_ARCHIVE.TrimEnd('/') }
        $userHome = $HOME
        if ($env:VITRA_HOME) { $userHome = $env:VITRA_HOME }

        # Preconditions, before any write.
        $winget = Get-Command winget -ErrorAction SilentlyContinue
        if (-not $winget) { throw 'WinGet is missing. Install WinGet 1.11 or later, then run this again.' }
        $wingetVersion = [string](& winget --version)

        if ($wingetVersion -notmatch 'v?(\d+)\.(\d+)' -or [version]"$($Matches[1]).$($Matches[2])" -lt [version]'1.11') {
            throw "WinGet $($wingetVersion.Trim()) is too old. Install WinGet 1.11 or later, then run this again."
        }

        if (-not (Get-Command git -ErrorAction SilentlyContinue)) { throw 'Git is missing. Install Git, then run this again.' }

        $checkout = $env:VITRA_DIR
        if (-not $checkout) { $checkout = Join-Path (Join-Path $userHome '.config') 'vitra' }
        # .NET resolves relative paths against another directory than PowerShell.
        $checkout = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($checkout)
        $machine = Find-Machine $checkout

        if (-not $machine -and (Test-Path -LiteralPath $checkout) -and @(Get-ChildItem -LiteralPath $checkout -Force).Count -gt 0) {
            throw "'$checkout' is not empty and holds no machine.psd1, in it or in windows/. Set VITRA_DIR to another checkout."
        }

        # The template wrapper on main runs upgrade self.
        $commit = [string](Invoke-GitHubJson $api "repos/$repo/commits/main").sha
        if ($commit -notmatch '^[0-9a-f]{40}$') { throw "GitHub returned no commit for $repo main." }
        $temporary = Join-Path ([IO.Path]::GetTempPath()) ('vitra-install-' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $temporary | Out-Null
        $archive = Join-Path $temporary 'core.tar.gz'
        $progress = $ProgressPreference
        $ProgressPreference = 'SilentlyContinue'

        try {
            Invoke-WebRequest -UseBasicParsing -Uri "$archiveBase/$repo/archive/$commit.tar.gz" -OutFile $archive
        } finally {
            $ProgressPreference = $progress
        }

        # Git Bash puts the tar of GNU first on PATH, which reads 'C:' as a host.
        & (Join-Path ([Environment]::SystemDirectory) 'tar.exe') -xzf $archive -C $temporary
        if ($LASTEXITCODE -ne 0) { throw "tar failed with exit code $LASTEXITCODE." }
        $core = @(Get-ChildItem -LiteralPath $temporary -Directory)
        if ($core.Count -ne 1) { throw 'The core archive has no single top directory.' }
        $template = Join-Path $core[0].FullName 'templates\machine'
        Get-ChildItem -LiteralPath $core[0].FullName -Recurse -File | Unblock-File -ErrorAction SilentlyContinue

        if (-not $machine) {
            if ($env:VITRA_REPO) {
                $shown = Hide-Credentials $env:VITRA_REPO
                Write-Host "Cloning $shown into $checkout"
                & git clone --quiet $env:VITRA_REPO $checkout
                if ($LASTEXITCODE -ne 0) { throw "git clone $shown failed with exit code $LASTEXITCODE." }
                $machine = Find-Machine $checkout
                if (-not $machine) { throw "$shown holds no machine.psd1, at its root or in windows/." }
            } else {
                Write-Host "Creating a machine repository from the template in $checkout"
                New-Item -ItemType Directory -Force -Path $checkout | Out-Null
                Get-ChildItem -LiteralPath $template -Force | Copy-Item -Destination $checkout -Recurse
                & git -C $checkout init --quiet
                if ($LASTEXITCODE -ne 0) { throw "git init failed with exit code $LASTEXITCODE." }
                & git -C $checkout add --all
                if ($LASTEXITCODE -ne 0) { throw "git add failed with exit code $LASTEXITCODE." }
                $machine = $checkout
            }
        } elseif ($env:VITRA_REPO) {
            $origin = ''

            if (Test-Path -LiteralPath (Join-Path $checkout '.git')) {
                # config --get prints nothing and exits 1 for a missing remote.
                $origin = (@(& git -C $checkout config --get remote.origin.url) -join '').Trim()
            }

            if ($origin -ne $env:VITRA_REPO) { Write-Warning "$checkout has origin '$(Hide-Credentials $origin)', not VITRA_REPO '$(Hide-Credentials $env:VITRA_REPO)'. Upgrading it." }
        }

        $wrapper = Join-Path $template 'vitra.ps1'
        $own = Join-Path $machine 'vitra.ps1'

        if (-not (Test-Path -LiteralPath $own) -or ([IO.File]::ReadAllText($own).Replace("`r`n", "`n") -ne [IO.File]::ReadAllText($wrapper).Replace("`r`n", "`n"))) {
            Write-Warning "$own differs from the template. Copy $repo/templates/machine/vitra.ps1 at $commit over it."
        }

        $policy = [string](Get-ExecutionPolicy)

        if (@('Unrestricted', 'RemoteSigned', 'Bypass') -contains $policy) {
            # In this process, as the vitra profile function runs it: WinGet keeps
            # this console's mode, so its progress, colors and encoding work.
            $wrapperArguments = @{ Command = 'upgrade'; Names = @('self'); MachineRoot = $machine }
            if ($env:VITRA_YES -eq '1') { $wrapperArguments['Yes'] = $true }
            & $wrapper @wrapperArguments
            if ($LASTEXITCODE -ne 0) { throw "upgrade self failed with exit code $LASTEXITCODE." }
        } else {
            # The policy blocks script files here; run a RemoteSigned process.
            $arguments = @('-NoProfile', '-ExecutionPolicy', 'RemoteSigned')
            $nonInteractive = [Console]::IsInputRedirected -or @([Environment]::GetCommandLineArgs() | Where-Object { $_ -match '^-noni(n(t(e(r(a(c(t(i(v(e)?)?)?)?)?)?)?)?)?)?$' }).Count -gt 0
            if ($nonInteractive) { $arguments += '-NonInteractive' }
            $arguments += @('-File', $wrapper, 'upgrade', 'self', '-MachineRoot', $machine)
            if ($env:VITRA_YES -eq '1') { $arguments += '-Yes' }
            # The console host, also under the ISE: pwsh for 7, powershell.exe for 5.1.
            $shell = Join-Path $PSHOME 'powershell.exe'
            if ($PSVersionTable.PSEdition -eq 'Core') { $shell = (Get-Process -Id $PID).Path }
            $quoted = @($arguments | ForEach-Object { if ($_ -match '[\s"]') { '"' + ($_ -replace '"', '\"') + '"' } else { $_ } })
            $process = Start-Process -FilePath $shell -ArgumentList $quoted -NoNewWindow -Wait -PassThru
            if ($process.ExitCode -ne 0) { throw "upgrade self failed with exit code $($process.ExitCode)." }
        }

        Write-Host "Vitra is ready in $machine."
    } catch {
        # An error record of this block makes the error view of Windows
        # PowerShell print the whole script, so the message leaves below.
        $failure = "install: $($_.Exception.Message)"
    } finally {
        if ($temporary) { Remove-Item -LiteralPath $temporary -Recurse -Force -ErrorAction SilentlyContinue }
    }

    if ($failure -and $MyInvocation.MyCommand.ScriptBlock.File) {
        # A run of this file: one line, and the status of the process.
        if ($Host.Name -eq 'ConsoleHost') { [Console]::Error.WriteLine($failure) } else { $Host.UI.WriteErrorLine($failure) }
        exit 1
    }

    # Under iex, the session stays, and the caller gets a terminating error:
    # `powershell -Command "irm ... | iex"` then exits with 1.
    if ($failure) { throw $failure }
}
