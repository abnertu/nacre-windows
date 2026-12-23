# Downloads and lookups on GitHub.
Set-StrictMode -Version Latest

# Download a source archive or a release asset from GitHub.
function Save-NwGitHubFile {
    param([string]$Uri, [string]$OutFile)
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    # The artifact keeps the real URL; only the request honors the test seam.
    if ($env:NACRE_WINDOWS_GITHUB_ARCHIVE) { $Uri = $Uri.Replace('https://github.com', $env:NACRE_WINDOWS_GITHUB_ARCHIVE.TrimEnd('/')) }
    $progress = $ProgressPreference
    $ProgressPreference = 'SilentlyContinue'

    try {
        Invoke-WebRequest -UseBasicParsing -Uri $Uri -OutFile $OutFile
    } finally {
        $ProgressPreference = $progress
    }
}

function Get-NwArchiveUrl {
    param([string]$Repo, [string]$Rev)
    return "https://github.com/$Repo/archive/$Rev.tar.gz"
}

function Get-NwAssetUrl {
    param([string]$Repo, [string]$Tag, [string]$Asset)
    return "https://github.com/$Repo/releases/download/$Tag/$Asset"
}

# Text from the GitHub API, for one media type below application/vnd.github.
function Read-NwGitHubApi {
    param([string]$Path, [string]$MediaType)
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $headers = @{ Accept = "application/vnd.github.$MediaType"; 'User-Agent' = 'nacre-windows' }
    $api = 'https://api.github.com'
    if ($env:NACRE_WINDOWS_GITHUB_API) { $api = $env:NACRE_WINDOWS_GITHUB_API.TrimEnd('/') }
    $content = (Invoke-WebRequest -UseBasicParsing -Uri "$api/$Path" -Headers $headers).Content
    # PowerShell 7 returns bytes for a media type that it does not know.
    if ($content -is [byte[]]) { $content = [System.Text.Encoding]::UTF8.GetString($content) }
    return ([string]$content).Trim()
}

function Resolve-NwGitHubRelease {
    param([string]$Repo)
    return [string](ConvertFrom-Json (Read-NwGitHubApi -Path "repos/$Repo/releases/latest" -MediaType 'json')).tag_name
}

function Resolve-NwGitHubRev {
    param([string]$Repo, [string]$Ref = 'HEAD')
    $rev = Read-NwGitHubApi -Path "repos/$Repo/commits/$Ref" -MediaType 'sha'
    if ($rev -notmatch '^[0-9a-f]{40}$') { throw "GitHub returned no commit for '$Repo' at '$Ref'." }
    return $rev
}
