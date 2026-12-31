# Vitra PowerShell profile for Windows PowerShell 5.1 and PowerShell 7.
# Dot-source it from $PROFILE.CurrentUserCurrentHost of each host. Put
# personal additions in ~/.config/powershell/profile.d/*.ps1.
# Keep this file ASCII: Windows PowerShell 5.1 misreads UTF-8 without a BOM.

Import-Module PSReadLine -ErrorAction SilentlyContinue

try {
    Set-PSReadLineOption -PredictionSource History -ErrorAction Stop
    Set-PSReadLineOption -HistorySearchCursorMovesToEnd
    Set-PSReadLineKeyHandler -Chord UpArrow -Function HistorySearchBackward
    Set-PSReadLineKeyHandler -Chord DownArrow -Function HistorySearchForward
} catch {
    # Older PSReadLine versions have no prediction support.
}

$vitraProfileDirectory = Join-Path $PSScriptRoot 'profile.d'

if (Test-Path -LiteralPath $vitraProfileDirectory) {
    foreach ($vitraProfileFile in Get-ChildItem -LiteralPath $vitraProfileDirectory -Filter '*.ps1' | Sort-Object Name) {
        . $vitraProfileFile.FullName
    }
}

Remove-Variable -Name vitraProfileDirectory, vitraProfileFile -ErrorAction SilentlyContinue

# The listing shortcuts of Forma.
if (Get-Command lsd -CommandType Application -ErrorAction SilentlyContinue) {
    function l { lsd -l @args }

    function la { lsd -a @args }

    function ll { lsd -al @args }

    function lt { lsd --tree @args }
}

# vitra runs the machine wrapper from any directory. The checkout is
# VITRA_DIR, else ~/.config/vitra; the machine is the checkout or its
# windows/ subdirectory, whichever holds machine.psd1.
function vitra {
    # A parameter without an attribute keeps this a simple function, so each
    # other argument and option reaches the wrapper through $args.
    param([string]$Command)
    $vitraHome = $HOME
    if ($env:VITRA_HOME) { $vitraHome = $env:VITRA_HOME }
    $checkout = $env:VITRA_DIR
    if (-not $checkout) { $checkout = Join-Path (Join-Path $vitraHome '.config') 'vitra' }
    $tried = @($checkout, (Join-Path $checkout 'windows'))
    $first = @()
    if ($Command) { $first = @($Command) }

    foreach ($root in $tried) {
        if (Test-Path -LiteralPath (Join-Path $root 'machine.psd1')) {
            & (Join-Path $root 'vitra.ps1') @first @args
            return
        }
    }

    Write-Error "No Vitra machine in '$($tried -join "' or '")'. Set VITRA_DIR to the checkout."
}

# Tab completes the command of vitra. The names come from 'vitra help' of the
# pinned core, one time for each session, so no second list exists.
Register-ArgumentCompleter -CommandName vitra -ParameterName Command -ScriptBlock {
    # PowerShell gives the command, the parameter and then the typed word.
    $wordToComplete = $args[2]

    if (-not $global:VitraCommandNames) {
        $ErrorActionPreference = 'Continue'
        # A command line of the help text starts with two spaces and its name.
        $names = @((vitra help 2>$null) -split '\r?\n' | ForEach-Object { if ($_ -cmatch '^  ([a-z]+)(  | \[| [a-z]+\b|$)') { $Matches[1] } } | Select-Object -Unique)
        if ($names.Count -gt 0) { $global:VitraCommandNames = $names }
    }

    @($global:VitraCommandNames) | Where-Object { $_ -like "$wordToComplete*" } | Sort-Object
}

# Starship reads ~/.config/starship.toml by default.
if (Get-Command starship -ErrorAction SilentlyContinue) {
    Invoke-Expression (& starship init powershell)
}
