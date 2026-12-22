@echo off
rem Without parentheses: cmd would end a block at a ")" in the arguments.
if defined XDG_CONFIG_HOME goto declared
python "%~dp0..\..\.config\herdr-compose\pcw" %*
exit /b %errorlevel%

:declared
python "%XDG_CONFIG_HOME%\herdr-compose\pcw" %*
