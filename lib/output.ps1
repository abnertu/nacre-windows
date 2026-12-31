# The lines that the commands print: the markers of a plan, the styles and the
# decision whether a line takes a color. The meanings are those of
# host_engine.output, which Forma prints with.
Set-StrictMode -Version Latest

# A style is a console color, not an SGR sequence. Write-Host keeps a color out
# of the text, so a redirected or captured line holds no escape code, and
# Windows PowerShell 5.1 needs no virtual terminal. A dark color is a base color
# of SGR, and the other ones are the bold forms. No console color is only bold
# or dim, so DarkGray is the quiet style. The console of Windows PowerShell
# shows DarkYellow as light gray.
$script:VitraStyles = @{
    Good      = 'DarkGreen'
    Waits     = 'DarkYellow'
    Attention = 'Yellow'
    Error     = 'Red'
    Removed   = 'DarkRed'
    Heading   = 'Cyan'
    Quiet     = 'DarkGray'
}

# The style of each marker of a plan line: + an addition, ~ a change, - a note
# or a skipped resource, ! a conflict that stops switch, = no change. The
# marker carries the meaning, so a line without a color says the same.
$script:VitraMarkers = @{ '+' = 'Good'; '~' = 'Waits'; '-' = 'Attention'; '!' = 'Error'; '=' = 'Quiet' }

function Test-VitraTerminal {
    param([switch]$ErrorStream)
    if ($ErrorStream) { return -not [Console]::IsErrorRedirected }
    return -not [Console]::IsOutputRedirected
}

# Whether a line takes a color: on a terminal, with a TERM that is not dumb,
# and without a NO_COLOR or a CI that has a value. A Windows console sets no
# TERM, so a missing TERM turns no color off. An empty NO_COLOR turns none off
# either: .NET 9 stores a variable that PowerShell clears with $null as empty.
function Test-VitraDecorated {
    param([switch]$ErrorStream)
    return (Test-VitraTerminal -ErrorStream:$ErrorStream) -and -not $env:NO_COLOR -and -not $env:CI -and $env:TERM -ne 'dumb'
}

# Print one line: $Text in a style, then $Rest without one. A line without a
# color is one call of Write-Host, so a capture of the information stream gets
# one record for each line.
function Write-VitraLine {
    param([string]$Text, [string]$Style, [string]$Rest)
    if ($Style -and -not $script:VitraStyles.ContainsKey($Style)) { throw "'$Style' is no style." }

    if (-not $Style -or -not (Test-VitraDecorated)) {
        Write-Host "$Text$Rest"
        return
    }

    if ($Rest) {
        Write-Host $Text -ForegroundColor $script:VitraStyles[$Style] -NoNewline
        Write-Host $Rest
    } else {
        Write-Host $Text -ForegroundColor $script:VitraStyles[$Style]
    }
}

# Print the message of a failure to the error stream, so that the output of a
# command such as packages -Json holds no error.
function Write-VitraError {
    param([string]$Text)

    # A host without a console, such as the ISE or a remote session, shows
    # nothing that goes to the console streams.
    if ($Host.Name -ne 'ConsoleHost') {
        $Host.UI.WriteErrorLine($Text)
        return
    }

    $color = Test-VitraDecorated -ErrorStream
    if ($color) { [Console]::ForegroundColor = $script:VitraStyles['Error'] }

    try {
        [Console]::Error.WriteLine($Text)
    } finally {
        if ($color) { [Console]::ResetColor() }
    }
}

function Write-VitraHeading {
    param([string]$Text)
    Write-VitraLine -Text "==> $Text" -Style Heading
}

function New-VitraPlan { return @{ Changes = 0; Unchanged = 0; Conflicts = 0 } }

# Print the line of one resource of a plan, and count it. A line without a
# change needs -Verbose.
function Add-VitraChange {
    param([System.Collections.IDictionary]$Plan, [string]$Kind, [string]$Text)
    if (-not $script:VitraMarkers.ContainsKey($Kind)) { throw "'$Kind' is no marker of a plan line." }
    if (@('+', '~') -contains $Kind) { $Plan.Changes++ }
    if ($Kind -eq '=') { $Plan.Unchanged++ }
    if ($Kind -eq '!') { $Plan.Conflicts++ }
    if ($Kind -eq '=' -and $VerbosePreference -ne 'Continue') { return }
    Write-VitraLine -Text "$Kind $Text" -Style $script:VitraMarkers[$Kind]
}

function Write-VitraPlanSummary {
    param([System.Collections.IDictionary]$Plan)
    $noun = 'changes'
    if ($Plan.Changes -eq 1) { $noun = 'change' }
    $line = "Plan: $($Plan.Changes) $noun, $($Plan.Unchanged) unchanged"
    if ($Plan.Conflicts -eq 1) { $line += ', 1 conflict that stops switch' }
    if ($Plan.Conflicts -gt 1) { $line += ", $($Plan.Conflicts) conflicts that stop switch" }
    Write-VitraLine -Text "$line."
}
