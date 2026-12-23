# Package reference

Generated from `roles/` and its comments by `scripts/docs.ps1`. Do not edit it.
The `workstation` role extends `minimal`. A machine can withdraw each entry.
The last column names the package of [nacre](https://github.com/abnertu/nacre), or says why only Windows has it.

| WinGet id | Role | In nacre |
| --- | --- | --- |
| `7zip.7zip` | `minimal` | p7zip |
| `Anthropic.Claude` | `workstation` | claude-desktop |
| `Anthropic.ClaudeCode` | `workstation` | claude-code |
| `BurntSushi.ripgrep.MSVC` | `minimal` | ripgrep |
| `Casey.Just` | `minimal` | just |
| `DEVCOM.Lua` | `minimal` | lua |
| `Fastfetch-cli.Fastfetch` | `minimal` | fastfetch |
| `Git.Git` | `minimal` | git |
| `GitHub.cli` | `minimal` | gh |
| `Herdr.Herdr` | `minimal` | herdr |
| `ImageMagick.ImageMagick` | `workstation` | imagemagick |
| `JernejSimoncic.Wget` | `minimal` | wget |
| `JesseDuffield.lazygit` | `minimal` | lazygit |
| `LizardByte.Sunshine` | `workstation` | sunshine |
| `Microsoft.PowerShell` | `minimal` | Replaces zsh, which does not run on Windows. |
| `Neovim.Neovim` | `minimal` | neovim |
| `OpenAI.Codex` | `workstation` | codex |
| `OpenJS.NodeJS.LTS` | `minimal` | nodejs |
| `Python.Python.3.14` | `minimal` | python |
| `RedHat.Podman` | `workstation` | podman |
| `Starship.Starship` | `minimal` | Replaces Powerlevel10k, which supports only zsh. |
| `Tailscale.Tailscale` | `workstation` | tailscale |
| `Vencord.Vesktop` | `workstation` | vesktop |
| `Vicinae.Vicinae` | `workstation` | vicinae |
| `Zen-Team.Zen-Browser` | `workstation` | zen-browser |
| `aristocratos.btop4win` | `minimal` | btop |
| `charmbracelet.gum` | `minimal` | gum |
| `hpjansson.Chafa` | `minimal` | chafa |
| `jqlang.jq` | `minimal` | jq |
| `junegunn.fzf` | `minimal` | fzf |
| `karlstav.cava` | `workstation` | cava |
| `lsd-rs.lsd` | `minimal` | lsd |
| `pnpm.pnpm` | `minimal` | pnpm |
| `sharkdp.bat` | `minimal` | bat |
| `sharkdp.fd` | `minimal` | fd |
| `shinchiro.mpv` | `workstation` | mpv |
| `tldr-pages.tlrc` | `minimal` | tldr |
| `tree-sitter.tree-sitter-cli` | `minimal` | tree-sitter |
| `twpayne.chezmoi` | `minimal` | Replaces Home Manager, which does not run on Windows. |
| `wez.wezterm` | `workstation` | Replaces Ghostty, which has no Windows version. |
| `yt-dlp.yt-dlp` | `minimal` | yt-dlp |

## Sources, tools and modules

| Name | Kind | Role | Origin |
| --- | --- | --- | --- |
| `PSReadLine` | module | `minimal` | `PSReadLine` in the PowerShell Gallery |
| `HerdrCompose` | source | `minimal` | `abnertu/herdr-compose` |
| `Neovim` | source | `minimal` | `abnertu/orbit.nvim` |
| `WezTerm` | source | `workstation` | `Orbit-Lua/wezterm` |
| `ProcessCompose` | tool | `minimal` | `F1bonacc1/process-compose` |
