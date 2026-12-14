@echo off
rem Adds right-click entries to Explorer, on a folder and on empty space inside a folder.
rem Current user only, no admin needed. It asks which ones; or pass them as an argument, e.g. install.cmd 245.
rem   1-3: "Open in Herdr" (+ Claude / + Copilot) add a new space to the open Herdr window, never a second window.
rem   4-5: "Open Claude here" / "Open Copilot here" open a plain terminal window, update the CLI and start it.
rem        They use the same registry keys as the older add-claude/add-copilot-context-menu.bat, so they replace those.
rem Run it again to update or change the choice; uninstall.cmd removes everything it adds.

setlocal
rem HERDR_MENU_TARGET, HERDR_MENU_CLASSES and HERDR_MENU_NOPAUSE exist for the tests only.
set "TARGET_DIR=%LOCALAPPDATA%\herdr-context-menu"
if defined HERDR_MENU_TARGET set "TARGET_DIR=%HERDR_MENU_TARGET%"
set "SCRIPT=%TARGET_DIR%\herdr-here.ps1"
set "ICON=%LOCALAPPDATA%\Programs\herdr-app\herdr-app.exe"
set "RUN=powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File \"%SCRIPT%\""
set "CLASSES=HKCU\Software\Classes\Directory"
if defined HERDR_MENU_CLASSES set "CLASSES=%HERDR_MENU_CLASSES%"

if not exist "%~dp0herdr-here.ps1" (
    echo herdr-here.ps1 must sit next to install.cmd.
    goto :fail
)
rem The choice is only ever expanded after it is validated: & | ^ in it must never reach a command line.
set "MENU_CHOICE=%~1"
if defined MENU_CHOICE goto :check_choice
echo Which right-click entries do you want? Type the numbers, e.g. 2, 24 or 2345.
echo.
echo   In the Herdr app (a new space in the open Herdr window):
echo     1 = Open in Herdr            (a terminal only)
echo     2 = Open in Herdr + Claude   (starts Claude Code)
echo     3 = Open in Herdr + Copilot  (starts GitHub Copilot CLI)
echo.
echo   In a plain terminal window (no Herdr needed):
echo     4 = Open Claude here         (updates and starts Claude Code)
echo     5 = Open Copilot here        (updates and starts GitHub Copilot CLI)
echo.
set /p "MENU_CHOICE=Your choice (Enter = all five): "
if not defined MENU_CHOICE set "MENU_CHOICE=12345"
:check_choice
rem SET prints the value as data, so this checks it without parsing it as a command.
set MENU_CHOICE| "%SystemRoot%\System32\findstr.exe" /r /x "MENU_CHOICE=[1-5][1-5]*" >nul || (
    echo That is not a valid choice: use only the digits 1 to 5, e.g. 2 or 24.
    goto :fail
)

if not exist "%TARGET_DIR%" mkdir "%TARGET_DIR%" || goto :fail
copy /y "%~dp0herdr-here.ps1" "%SCRIPT%" >nul || goto :fail

rem Arguments: choice digit, menu key, menu text, agent (empty: none), where (herdr or terminal).
rem An entry not chosen is removed, so running again with a new choice replaces the old one.
call :entry 1 HerdrHere        "Open in Herdr"           ""        herdr    || goto :fail
call :entry 2 HerdrHereClaude  "Open in Herdr + Claude"  "claude"  herdr    || goto :fail
call :entry 3 HerdrHereCopilot "Open in Herdr + Copilot" "copilot" herdr    || goto :fail
call :entry 4 ClaudeHere       "Open Claude here"        "claude"  terminal || goto :fail
call :entry 5 CopilotHere      "Open Copilot here"       "copilot" terminal || goto :fail

echo Done. Right-click a folder (or inside one) and choose one of the new entries.
echo On Windows 11 it is under "Show more options".
echo The script was copied to %SCRIPT%.
if not defined HERDR_MENU_NOPAUSE pause
exit /b 0

:entry
echo(%MENU_CHOICE%| "%SystemRoot%\System32\find.exe" "%~1" >nul || goto :entry_remove
echo Adding   "%~3"
rem Explorer passes the folder as %V on folder background, %1 on a folder icon.
call :register "%CLASSES%\Background\shell\%~2" "%~3" "%~4" V %~5 || exit /b 1
call :register "%CLASSES%\shell\%~2"            "%~3" "%~4" 1 %~5 || exit /b 1
exit /b 0
:entry_remove
call :remove "%CLASSES%\Background\shell\%~2" || exit /b 1
call :remove "%CLASSES%\shell\%~2" || exit /b 1
exit /b 0

:remove
rem Deletes a key if it exists; a failed delete is an error, a missing key is not.
reg query "%~1" >nul 2>&1 || exit /b 0
reg delete "%~1" /f >nul || (
    echo Could not remove "%~1".
    exit /b 1
)
exit /b 0

:register
rem Arguments: registry key, menu text, agent, folder placeholder letter (V or 1), where (herdr or terminal).
rem Only the letter is passed through CALL, which would otherwise expand a %%V a second time.
reg add "%~1" /ve /d "%~2" /f >nul || exit /b 1
reg add "%~1" /v MultiSelectModel /d Single /f >nul || exit /b 1
if "%~5"=="terminal" (
    rem Same command as the older add-*-context-menu.bat: cmd does not treat \ as an escape, so C:\ is fine.
    reg delete "%~1" /v Icon /f >nul 2>&1
    reg add "%~1\command" /ve /d "cmd.exe /k cd /d \"%%%~4\" & %~3 update & %~3" /f >nul || exit /b 1
    exit /b 0
)
rem -Folder stays LAST: a drive root arrives as C:\ and its backslash escapes the closing quote.
set "AGENT_ARG="
if not "%~3"=="" set "AGENT_ARG= -Agent %~3"
reg add "%~1" /v Icon /d "%ICON%" /f >nul || exit /b 1
reg add "%~1\command" /ve /d "%RUN%%AGENT_ARG% -Folder \"%%%~4\"" /f >nul || exit /b 1
exit /b 0

:fail
echo Install failed.
if not defined HERDR_MENU_NOPAUSE pause
exit /b 1
