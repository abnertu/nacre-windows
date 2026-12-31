# Downloads: a time limit for the whole answer, and another attempt only
# where one can help.
. (Join-Path $script:CoreRoot 'lib\web.ps1')

Test 'a download tries again after a busy server, and not after a wrong name' {
    $web = Start-TestWeb @{ '/busy' = @{ Times = 1; Status = 503; Body = 'done' }; '/down' = @{ Times = 9; Status = 503 } }

    try {
        Assert-True ((Invoke-VitraWebRequest -Uri "$($web.Url)/busy" -DelaySeconds 0) -ceq 'done') 'The second attempt gave no answer.'
        $file = Join-Path (New-TestRoot) 'file'
        $web.Routes['/busy']['Times'] = 1
        Assert-True ($null -eq (Invoke-VitraWebRequest -Uri "$($web.Url)/busy" -OutFile $file -DelaySeconds 0)) 'A download to a file has output.'
        Assert-True ((Read-TestText $file) -ceq 'done') 'The file is not the answer.'

        Assert-Throws { Invoke-VitraWebRequest -Uri "$($web.Url)/down" -DelaySeconds 0 } 'answered 503'
        Assert-True (@($web.Log.ToArray() | Where-Object { $_ -eq '/down' }).Count -eq 3) 'A busy server did not get three attempts.'
        Assert-Throws { Invoke-VitraWebRequest -Uri "$($web.Url)/missing" -DelaySeconds 0 } 'answered 404'
        Assert-True (@($web.Log.ToArray() | Where-Object { $_ -eq '/missing' }).Count -eq 1) 'A wrong name got another attempt.'
    } finally {
        Stop-TestWeb $web
    }
}

Test 'a download ends at its time limit when the answer stops in the body' {
    $web = Start-TestWeb @{ '/stall' = @{ Times = 1; Stall = 6; Body = 'late' } }

    try {
        $watch = [Diagnostics.Stopwatch]::StartNew()
        Assert-Throws { Invoke-VitraWebRequest -Uri "$($web.Url)/stall" -TimeoutSeconds 1 -Attempts 1 } 'no complete answer in 1 s'
        Assert-True ($watch.Elapsed.TotalSeconds -lt 5) "The limit of 1 s took $($watch.Elapsed.TotalSeconds) s."
    } finally {
        Stop-TestWeb $web
    }
}

Test 'a redirect to another host gets no Authorization header' {
    $other = Start-TestWeb @{ '/asset' = 'bytes' }
    $web = Start-TestWeb @{ '/api' = @{ Location = "$($other.Url)/asset" }; '/near' = @{ Location = '/same' }; '/same' = 'here' }

    try {
        $headers = @{ Authorization = 'Bearer fixture' }
        Assert-True ((Invoke-VitraWebRequest -Uri "$($web.Url)/api" -Headers $headers) -ceq 'bytes') 'The redirect gave no answer.'
        Assert-True ((Invoke-VitraWebRequest -Uri "$($web.Url)/near" -Headers $headers) -ceq 'here') 'The relative redirect gave no answer.'
        Assert-True ((@($web.Authorized.ToArray()) -join ' ') -ceq '/api /near /same') "The first host got the header for: $(@($web.Authorized.ToArray()) -join ' ')"
        Assert-True ($other.Authorized.Count -eq 0) 'The other host got the Authorization header.'

        # A circle ends at the limit, and an answer without an address is no circle.
        $web.Routes['/round'] = @{ Location = '/round' }
        Assert-Throws { Invoke-VitraWebRequest -Uri "$($web.Url)/round" } 'more than 5 redirects'
        Assert-True (@($web.Log.ToArray() | Where-Object { $_ -eq '/round' }).Count -eq 6) 'The circle did not end after 5 redirects.'
        $web.Routes['/nowhere'] = @{ Location = ' ' }
        Assert-Throws { Invoke-VitraWebRequest -Uri "$($web.Url)/nowhere" } 'answered 302 without an address'
        Assert-Throws { Get-VitraRedirectAddress -From 'https://api.fixture.test/a' -Location 'http://api.fixture.test/a' } 'redirects from https to .http://api\.fixture\.test'
        Assert-True ((Get-VitraRedirectAddress -From 'https://api.fixture.test/a' -Location '/b').AbsoluteUri -ceq 'https://api.fixture.test/b') 'A relative address left its host.'
    } finally {
        Stop-TestWeb $web
        Stop-TestWeb $other
    }
}
