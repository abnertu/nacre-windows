# The pinned downloads of the recorder. record-in-sandbox.ps1 downloads each
# file and checks it, and sandbox-setup.ps1 installs it in Windows Sandbox.
# Directory: where an archive is extracted below C:\tools.
@{
    'PowerShell-7.7.1-win-x64.zip'         = @{
        Url       = 'https://github.com/PowerShell/PowerShell/releases/download/v7.7.1/PowerShell-7.7.1-win-x64.zip'
        Sha256    = '8f4c3878c8da9a5a599c23294fd585ab3c4269a4ec140cf18b7904cdca132a48'
        Directory = 'pwsh'
    }

    'MinGit-2.56.1.2-64-bit.zip'           = @{
        Url       = 'https://github.com/git-for-windows/git/releases/download/v2.56.1.windows.2/MinGit-2.56.1.2-64-bit.zip'
        Sha256    = 'e9a9cad9be796c049d2bf709aadb728d85615011675b8e0c67548bda66f30d28'
        Directory = 'git'
    }

    'vhs_2.0.0_Windows_x86_64.zip'         = @{
        Url       = 'https://github.com/charmbracelet/vhs/releases/download/v2.0.0/vhs_2.0.0_Windows_x86_64.zip'
        Sha256    = 'e05f5f7d84a848573f70d774c4a1343195056ef2109bb233dbe543341c1a5736'
        Directory = 'vhs'
    }

    'ffmpeg-9.1-essentials_build.zip'      = @{
        Url       = 'https://github.com/GyanD/codexffmpeg/releases/download/9.1/ffmpeg-9.1-essentials_build.zip'
        Sha256    = 'b9bbbb3acece000cbeec994f856649354e52c773807841e78908374b24d658fd'
        Directory = 'ffmpeg'
    }

    'DesktopAppInstaller_Dependencies.zip' = @{
        Url       = 'https://github.com/microsoft/winget-cli/releases/download/v1.30.320/DesktopAppInstaller_Dependencies.zip'
        Sha256    = '30201a7a84d2204ec2f22729794f86f726cde5c6f33437d1e54a2bc113b500a0'
        Directory = 'winget-dependencies'
    }

    'winget.msixbundle'                    = @{
        Url    = 'https://github.com/microsoft/winget-cli/releases/download/v1.30.320/Microsoft.DesktopAppInstaller_8wekyb3d8bbwe.msixbundle'
        Sha256 = 'b2e5161a4e767b18965712a709ddb1b9c01e277a315deb0e125637fa2e627a3c'
    }

    'winget-license.xml'                   = @{
        Url    = 'https://github.com/microsoft/winget-cli/releases/download/v1.30.320/e53e159d00e04f729cc2180cffd1c02e_License1.xml'
        Sha256 = 'bcb15118ec47df24e3e6013a7006147c3a15b3a8104ed660fe87c8b4ed01f485'
    }

    'dsc.msixbundle'                       = @{
        Url    = 'https://github.com/PowerShell/DSC/releases/download/v3.3.0/DSC-3.3.0-Win.msixbundle'
        Sha256 = 'f4fe3d33cb7b23238a8dffea3caf89e10cee189d63b79d2f571a97fdd20dff37'
    }

    # A dependency of sharkdp.fd. Its installer needs minutes in Sandbox.
    'vc-redist.exe'                        = @{
        Url    = 'https://download.visualstudio.microsoft.com/download/pr/78d061c5-9ef3-42ab-98ed-3309d1095dc4/9C02C9ED120F671B900E6B9471D890E3B2414117A7E53F4AE2E855466FA2B7C9/VC_redist.x64.exe'
        Sha256 = '9c02c9ed120f671b900e6b9471d890e3b2414117a7e53f4ae2e855466fa2b7c9'
    }
}
