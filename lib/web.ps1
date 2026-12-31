# One way to download: each request has a time limit for the whole answer,
# and a lost connection or a busy server gets another attempt.
Set-StrictMode -Version Latest

# Wait for a task until the deadline. Invoke-WebRequest has no limit for an
# answer that stops in its body, so the wait is here.
function Wait-VitraWebTask {
    param($Task, [Diagnostics.Stopwatch]$Watch, [int]$TimeoutSeconds)

    try {
        # Short waits: PowerShell handles Ctrl+C only between two calls.
        while (-not $Task.Wait(200)) {
            if ($Watch.ElapsedMilliseconds -ge $TimeoutSeconds * 1000) { throw "no complete answer in $TimeoutSeconds s" }
        }
    } catch [AggregateException] {
        $inner = $_.Exception.InnerException
        while ($inner.InnerException) { $inner = $inner.InnerException }
        throw $inner.Message
    }

    return $Task.Result
}

# The address of a redirect. An answer over https never leads to http: the
# next request and its answer would cross the network in clear text.
function Get-VitraRedirectAddress {
    param([uri]$From, [uri]$Location)
    $address = New-Object uri $From, $Location
    if ($From.Scheme -eq 'https' -and $address.Scheme -ne 'https') { throw "the server redirects from https to '$($address.Scheme)://$($address.Authority)'" }
    return $address
}

# One GET. Returns @{ Content } or @{ Error; Retry }.
function Invoke-VitraWebAttempt {
    param([string]$Uri, [hashtable]$Headers, [string]$OutFile, [int]$TimeoutSeconds)
    $watch = [Diagnostics.Stopwatch]::StartNew()
    $handler = New-Object System.Net.Http.HttpClientHandler
    # The redirects are followed below, so that a credential never goes to
    # another host than the one of the request.
    $handler.AllowAutoRedirect = $false
    $client = New-Object System.Net.Http.HttpClient $handler
    $client.Timeout = [Threading.Timeout]::InfiniteTimeSpan
    $file = $null

    try {
        $address = [uri]$Uri

        foreach ($hop in 0..5) {
            $request = New-Object System.Net.Http.HttpRequestMessage ([System.Net.Http.HttpMethod]::Get, $address)

            foreach ($name in $Headers.Keys) {
                if ($name -eq 'Authorization' -and $address.Authority -ne ([uri]$Uri).Authority) { continue }
                [void]$request.Headers.TryAddWithoutValidation($name, [string]$Headers[$name])
            }

            $response = Wait-VitraWebTask ($client.SendAsync($request, [System.Net.Http.HttpCompletionOption]::ResponseHeadersRead)) $watch $TimeoutSeconds
            $status = [int]$response.StatusCode
            if ($status -lt 300 -or $status -ge 400) { break }
            if (-not $response.Headers.Location) { return @{ Error = "the server answered $status without an address to go to"; Retry = $false } }
            if ($hop -eq 5) { return @{ Error = 'the server sent more than 5 redirects'; Retry = $false } }
            try { $address = Get-VitraRedirectAddress -From $address -Location $response.Headers.Location } catch { return @{ Error = $_.Exception.Message; Retry = $false } }
            $response.Dispose()
        }

        if ($status -ge 400) {
            # Another attempt helps only when the server was busy. A wrong
            # name stays wrong, and a refused request counts against the limit.
            return @{ Error = "the server answered $status"; Retry = ($status -in 408, 429 -or $status -ge 500) }
        }

        if (-not $OutFile) { return @{ Content = [string](Wait-VitraWebTask ($response.Content.ReadAsStringAsync()) $watch $TimeoutSeconds) } }
        $stream = Wait-VitraWebTask ($response.Content.ReadAsStreamAsync()) $watch $TimeoutSeconds
        $file = [IO.File]::Create($OutFile)
        Wait-VitraWebTask ($stream.CopyToAsync($file)) $watch $TimeoutSeconds | Out-Null
        return @{ Content = $null }
    } catch {
        return @{ Error = $_.Exception.Message; Retry = $true }
    } finally {
        # This also ends a request that is still open after the deadline.
        $client.Dispose()
        if ($file) { $file.Dispose() }
    }
}

# GET a text, or a file with -OutFile. The time limit covers one attempt.
function Invoke-VitraWebRequest {
    param([string]$Uri, [hashtable]$Headers = @{}, [string]$OutFile, [int]$TimeoutSeconds = 0, [int]$Attempts = 3, [int]$DelaySeconds = 5)
    Add-Type -AssemblyName System.Net.Http
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

    if ($TimeoutSeconds -le 0) {
        $TimeoutSeconds = 60
        if ($OutFile) { $TimeoutSeconds = 900 }
    }

    foreach ($attempt in 1..$Attempts) {
        $result = Invoke-VitraWebAttempt -Uri $Uri -Headers $Headers -OutFile $OutFile -TimeoutSeconds $TimeoutSeconds

        if (-not $result.ContainsKey('Error')) {
            if ($OutFile) { return }
            return $result.Content
        }

        if (-not $result.Retry -or $attempt -eq $Attempts) { throw "The download of '$Uri' failed: $($result.Error)." }
        Write-Verbose "Attempt $attempt of '$Uri' failed: $($result.Error). The next one starts in $DelaySeconds s."
        Start-Sleep -Seconds $DelaySeconds
    }
}
