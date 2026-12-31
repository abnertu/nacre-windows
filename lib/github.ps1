# Downloads and lookups on GitHub.
Set-StrictMode -Version Latest

# Download a source archive or a release asset from GitHub.
function Save-VitraGitHubFile {
    param([string]$Uri, [string]$OutFile)
    # The artifact keeps the real URL; only the request honors the test seam.
    if ($env:VITRA_GITHUB_ARCHIVE) { $Uri = $Uri.Replace('https://github.com', $env:VITRA_GITHUB_ARCHIVE.TrimEnd('/')) }
    Invoke-VitraWebRequest -Uri $Uri -Headers @{ 'User-Agent' = 'vitra' } -OutFile $OutFile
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
    $headers = @{ Accept = "application/vnd.github.$MediaType"; 'User-Agent' = 'vitra' }
    $api = 'https://api.github.com'

    if ($env:VITRA_GITHUB_API) {
        $api = $env:VITRA_GITHUB_API.TrimEnd('/')
    } elseif ($env:GITHUB_TOKEN) {
        # Without a token, one address has 60 requests an hour, and the runners
        # of a workflow share addresses. The token goes to GitHub only.
        $headers['Authorization'] = "Bearer $env:GITHUB_TOKEN"
    }

    try {
        return ([string](Invoke-VitraWebRequest -Uri "$api/$Path" -Headers $headers)).Trim()
    } catch {
        if ($headers.ContainsKey('Authorization') -and $_.Exception.Message -match 'answered 401') { throw "GitHub refused the token of the variable GITHUB_TOKEN. Renew it, or remove the variable: Vitra needs no token. $($_.Exception.Message)" }
        throw
    }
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
