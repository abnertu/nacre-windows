# Scene 2, at 10x: the switch. TypingSpeed and each Sleep are 10 times their
# 1x value, so the typed command plays at the speed of the other scenes.
Output scene-2.gif
Output scene-2.ascii

Set Shell pwsh
Set FontSize 20
Set Width 1200
Set Height 600
Set Padding 24
Set Theme "TokyoNight"
Set PlaybackSpeed 10
Set TypingSpeed 600ms

Hide
Type `Set-Location $env:VITRA_DEMO_MACHINE; . $env:VITRA_DEMO_SESSION`
Enter
Wait+Screen@60s /(?m)^\$\s*$/
Show

Sleep 5s
Type ".\vitra.ps1 switch -Yes"
Sleep 5s
Enter
Wait+Screen@10m /(?m)^\$\s*$/
Sleep 15s

Hide
Type "Stop-VitraDemoSession"
Enter
Sleep 1s
