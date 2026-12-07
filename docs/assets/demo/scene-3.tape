# Scene 3, at 1x: the plan after the switch, and one home file.
Output scene-3.gif
Output scene-3.ascii

Set Shell pwsh
Set FontSize 20
Set Width 1200
Set Height 600
Set Padding 24
Set Theme "TokyoNight"
Set TypingSpeed 60ms

Hide
Type `Set-Location $env:NW_DEMO_MACHINE; . $env:NW_DEMO_SESSION`
Enter
Wait+Screen@60s /(?m)^\$\s*$/
Show

Sleep 500ms
Type ".\nacre.ps1 plan"
Sleep 500ms
Enter
Wait+Screen@4m /(?m)^\$\s*$/
Sleep 1s
Type "Get-Content ~\.config\git\config -Head 2"
Sleep 500ms
Enter
Wait+Screen@60s /(?m)^\$\s*$/
Sleep 3s

Hide
Type "Stop-NwDemoSession"
Enter
Sleep 1s
