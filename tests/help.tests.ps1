# The help command of the core entry point.

Test 'help prints the comment-based help, not only the syntax' {
    $root = New-TestRoot
    $result = Invoke-TestScript -Root $root -Script (Join-Path $script:CoreRoot 'nacre-windows.ps1') -Arguments @('help')
    Assert-Success $result
    # Get-Help falls back to the syntax line when it cannot read the help block.
    # It translates the section headings, so match the text of the block.
    Assert-Match $result.Output 'Commands:'
}
