# Desktop workstation, the default: minimal, the terminal, desktop programs,
# coding agents and services. nacre enables Tailscale and Podman in every
# role; here they are in this one, because they install a service or need WSL.
@{
    Extends  = 'minimal'
    Packages = @{
        'wez.wezterm'             = $true # Replaces Ghostty, which has no Windows version.
        'Zen-Team.Zen-Browser'    = $true # zen-browser
        'Vencord.Vesktop'         = $true # vesktop
        'Vicinae.Vicinae'         = $true # vicinae
        'LizardByte.Sunshine'     = $true # sunshine
        'shinchiro.mpv'           = $true # mpv
        'ImageMagick.ImageMagick' = $true # imagemagick
        'karlstav.cava'           = $true # cava
        'Anthropic.Claude'        = $true # claude-desktop
        'Anthropic.ClaudeCode'    = $true # claude-code
        'OpenAI.Codex'            = $true # codex
        'Tailscale.Tailscale'     = $true # tailscale
        'RedHat.Podman'           = $true # podman
    }
    Sources  = @{
        WezTerm = $true
    }
}
