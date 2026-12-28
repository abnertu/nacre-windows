# The pinned programs of format.ps1 and lint.ps1. get-tool.ps1 downloads each
# archive to the temporary directory and checks it.
@{
    # Layout, links and anchors of Markdown.
    rumdl      = @{
        Url    = 'https://github.com/rvben/rumdl/releases/download/v0.4.4/rumdl-v0.4.4-x86_64-pc-windows-msvc.zip'
        Sha256 = '30eff563102c7d9012294ca371e7230ffba347dc3f61a389a6ddcee57b31e519'
    }

    # Layout of YAML.
    yamlfmt    = @{
        Url    = 'https://github.com/google/yamlfmt/releases/download/v0.21.0/yamlfmt_0.21.0_Windows_x86_64.tar.gz'
        Sha256 = '07f80ce5d741eb4b0a9380ac78a19c7cb5bd44e2a9a47a5a04839e3ba54dd463'
    }

    # Defects of GitHub workflows.
    actionlint = @{
        Url    = 'https://github.com/rhysd/actionlint/releases/download/v1.7.12/actionlint_1.7.12_windows_amd64.zip'
        Sha256 = '6e7241b51e6817ea6a047693d8e6fed13b31819c9a0dd6c5a726e1592d22f6e9'
    }
}
