# status and packages: read-only views of the machine.

Test 'status reports the checkout, the core, the last switch and pending work' {
    $root = New-TestMachine -WithoutRoleModules
    $version = (Read-TestText (Join-Path $script:CoreRoot 'VERSION')).Trim()
    $before = Invoke-Vitra -Root $root -Arguments @('status')
    Assert-Success $before
    Assert-Match $before.Output '(?m)^Checkout +\S.*machine \(unknown\)'
    Assert-Match $before.Output "(?m)^Core +$([regex]::Escape($version)) \("
    Assert-Match $before.Output '(?m)^Last switch +unknown'
    Assert-Match $before.Output '(?m)^Pending +none'

    $machine = Join-Path $root 'machine'
    & git -C $machine init --quiet
    & git -C $machine add --all
    & git -C $machine -c user.name=test -c user.email=test@example.invalid -c commit.gpgsign=false -c core.hooksPath=NUL commit --quiet -m 'chore: declare'
    $revision = [string](& git -C $machine rev-parse --short=12 HEAD)
    Assert-Success (Invoke-Vitra -Root $root -Arguments @('switch', '-Yes'))
    Set-TestFile (Join-Path $root 'state\pending.json') '{ "Id": "x", "Started": "2026-01-02T03:04:05.0000000Z" }'
    $after = Invoke-Vitra -Root $root -Arguments @('status')
    Assert-Match $after.Output "(?m)^Checkout +\S.*machine \($revision\)"
    Assert-Match $after.Output "(?m)^Last switch +\d{4}-\d\d-\d\d \d\d:\d\d from $revision, generation 1"
    Assert-Match $after.Output '(?m)^Pending +a switch that started at 2026-01-0'
}

Test 'status works without Git on PATH' {
    $root = New-TestMachine -WithoutRoleModules
    $result = Invoke-Vitra -Root $root -Arguments @('status') -Environment @{ Path = [Environment]::SystemDirectory }
    Assert-Success $result
    Assert-Match $result.Output '(?m)^Core +\S+ \(unknown\)'
}

Test 'packages lists the owner, the state and the version of each package' {
    $settings = "    Packages = @{ 'Fixture.Own' = `$true; 'Fixture.Gone' = `$true; 'Fixture.Odd' = `$true; 'Fixture.Pinned' = @{ Enable = `$true; Version = '2.0' }; 'Starship.Starship' = `$false }"
    $root = New-TestMachine -WithoutRoleModules -Settings $settings
    $export = New-TestInstalledExport -Root $root -Without 'Fixture.Gone', 'Fixture.Odd' -Versions @{ 'Fixture.Pinned' = '1.5' }
    $document = ConvertFrom-Json (Read-TestText $export)
    $document.Sources[0].Packages += [pscustomobject]@{ PackageIdentifier = 'Other.App'; Version = '7.1' }
    [IO.File]::WriteAllText($export, (ConvertTo-Json -InputObject $document -Depth 6))
    # Export leaves out some installed packages, and gives them no version.
    $environment = @{ VITRA_FAKE_WINGET_INSTALLED = 'Fixture.Odd'; VITRA_FAKE_WINGET_EXPORT = $export; VITRA_FAKE_WINGET_UPGRADES = (New-TestUpgradeTable -Root $root -Ids @('Git.Git')) }

    $result = Invoke-Vitra -Root $root -Arguments @('packages', '-Json') -Environment $environment
    Assert-Success $result
    $json = ConvertFrom-Json $result.Output
    $rows = @{}
    foreach ($row in $json.Packages) { $rows[$row.Id] = "$($row.Owner) $($row.State) $($row.Installed)" }

    $expected = @{
        'Git.Git'           = 'minimal outdated 1.0'
        'wez.wezterm'       = 'workstation installed 1.0'
        'Fixture.Own'       = 'machine installed 1.0'
        'Fixture.Gone'      = 'machine missing '
        'Fixture.Odd'       = 'machine installed unknown'
        'Fixture.Pinned'    = 'machine different 1.5'
        'Starship.Starship' = 'minimal withdrawn 1.0'
    }

    foreach ($id in $expected.Keys) { Assert-True ($rows[$id] -ceq $expected[$id]) "$id has the row '$($rows[$id])', not '$($expected[$id])'." }
    Assert-True (@($json.Unmanaged).Count -eq 1 -and $json.Unmanaged[0].Id -eq 'Other.App') 'Unmanaged does not hold Other.App alone.'
    $table = Invoke-Vitra -Root $root -Arguments @('packages') -Environment $environment
    Assert-Match $table.Output '(?m)^Other\.App +- +unmanaged +7\.1'
    Assert-Match $table.Output '(?m)^Git\.Git +minimal +outdated +1\.0'
}

Test 'packages fails when WinGet does not answer' {
    $root = New-TestMachine -WithoutRoleModules
    foreach ($name in '1', '2') { Set-TestFile (Join-Path $root "fail\$name") 'x' }
    Assert-Failure (Invoke-Vitra -Root $root -Arguments @('packages') -Environment @{ VITRA_FAKE_WINGET_FAIL = (Join-Path $root 'fail') }) 'Cannot read the packages'
}
