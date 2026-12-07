# Scene 1, at 1x: the plan of a host that has no declared package.
Output scene-1.gif
Output scene-1.ascii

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
Sleep 3s

Hide
Type "Stop-NwDemoSession"
Enter
Sleep 1s
