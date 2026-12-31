# The pinned programs of format.ps1 and lint.ps1. get-tool.ps1 downloads each
# archive to the temporary directory and checks it.
@{
    # Layout and defects of TOML.
    taplo      = @{
        Url    = 'https://github.com/tamasfe/taplo/releases/download/0.10.0/taplo-windows-x86_64.zip'
        Sha256 = '1615eed140039bd58e7089109883b1c434de5d6de8f64a993e6e8c80ca57bdf9'
    }

    # Defects of YAML. It is a Python package with no program for Windows, so
    # get-tool.ps1 cannot fetch it. Install this version with:
    # python -m pip install yamllint==1.38.0
    yamllint   = @{ Version = '1.38.0' }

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

    # The home stage. tests/chezmoi.tests.ps1 runs plan and switch with it, so
    # that one known chezmoi proves the options and the status lines that
    # Vitra uses. Machines get chezmoi from WinGet, without a pin.
    chezmoi    = @{
        Url    = 'https://github.com/twpayne/chezmoi/releases/download/v2.75.1/chezmoi_2.75.1_windows_amd64.zip'
        Sha256 = 'e13386541e50c863de813816fc94504fecbe3e086bb1fd8c2c6ede2b517bd243'
    }

    # Defects of GitHub workflows.
    actionlint = @{
        Url    = 'https://github.com/rhysd/actionlint/releases/download/v1.7.12/actionlint_1.7.12_windows_amd64.zip'
        Sha256 = '6e7241b51e6817ea6a047693d8e6fed13b31819c9a0dd6c5a726e1592d22f6e9'
    }
}
