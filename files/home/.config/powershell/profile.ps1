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
    $vitraHome = $HOME
    if ($env:VITRA_HOME) { $vitraHome = $env:VITRA_HOME }
    $checkout = $env:VITRA_DIR
    if (-not $checkout) { $checkout = Join-Path (Join-Path $vitraHome '.config') 'vitra' }
    $tried = @($checkout, (Join-Path $checkout 'windows'))

    foreach ($root in $tried) {
        if (Test-Path -LiteralPath (Join-Path $root 'machine.psd1')) {
            & (Join-Path $root 'vitra.ps1') @args
            return
        }
    }

    Write-Error "No Vitra machine in '$($tried -join "' or '")'. Set VITRA_DIR to the checkout."
}

# Starship reads ~/.config/starship.toml by default.
if (Get-Command starship -ErrorAction SilentlyContinue) {
    Invoke-Expression (& starship init powershell)
}
