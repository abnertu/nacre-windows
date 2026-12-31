# Downloads and lookups on GitHub.
Set-StrictMode -Version Latest

# Download a source archive or a release asset from GitHub.
function Save-VitraGitHubFile {
    param([string]$Uri, [string]$OutFile)
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    # The artifact keeps the real URL; only the request honors the test seam.
    if ($env:VITRA_GITHUB_ARCHIVE) { $Uri = $Uri.Replace('https://github.com', $env:VITRA_GITHUB_ARCHIVE.TrimEnd('/')) }
    $progress = $ProgressPreference
    $ProgressPreference = 'SilentlyContinue'

    try {
        Invoke-WebRequest -UseBasicParsing -Uri $Uri -OutFile $OutFile
    } finally {
        $ProgressPreference = $progress
    }
}

function Get-VitraArchiveUrl {
    param([string]$Repo, [string]$Rev)
    return "https://github.com/$Repo/archive/$Rev.tar.gz"
}

function Get-VitraAssetUrl {
    param([string]$Repo, [string]$Tag, [string]$Asset)
    return "https://github.com/$Repo/releases/download/$Tag/$Asset"
}

# Text from the GitHub API, for one media type below application/vnd.github.
function Read-VitraGitHubApi {
    param([string]$Path, [string]$MediaType)
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $headers = @{ Accept = "application/vnd.github.$MediaType"; 'User-Agent' = 'vitra' }
    $api = 'https://api.github.com'
    if ($env:VITRA_GITHUB_API) { $api = $env:VITRA_GITHUB_API.TrimEnd('/') }
    $content = (Invoke-WebRequest -UseBasicParsing -Uri "$api/$Path" -Headers $headers).Content
    # PowerShell 7 returns bytes for a media type that it does not know.
    if ($content -is [byte[]]) { $content = [System.Text.Encoding]::UTF8.GetString($content) }
    return ([string]$content).Trim()
}

function Resolve-VitraGitHubRelease {
    param([string]$Repo)
    return [string](ConvertFrom-Json (Read-VitraGitHubApi -Path "repos/$Repo/releases/latest" -MediaType 'json')).tag_name
}

function Resolve-VitraGitHubRev {
    param([string]$Repo, [string]$Ref = 'HEAD')
    $rev = Read-VitraGitHubApi -Path "repos/$Repo/commits/$Ref" -MediaType 'sha'
    if ($rev -notmatch '^[0-9a-f]{40}$') { throw "GitHub returned no commit for '$Repo' at '$Ref'." }
    return $rev
}
