# Throw unless this process runs in Windows Sandbox. Only the Sandbox image
# has a ContainerType, and only its logon account uses the account ID 504. A
# workstation has that built-in account too, but disabled, so nobody runs as it.
$sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
$control = Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control'

if (-not $sid.EndsWith('-504') -or -not $control.PSObject.Properties['ContainerType']) {
    throw 'This is not Windows Sandbox. Run docs/assets/demo/record-in-sandbox.ps1, because the recorder installs packages and writes home files.'
}
