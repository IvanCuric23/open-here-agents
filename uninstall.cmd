@echo off
rem Removes every right-click entry install.cmd can add, and the copied script.
rem This includes "Open Claude here" / "Open Copilot here", also when the older add-*-context-menu.bat added them.

setlocal
rem HERDR_MENU_TARGET, HERDR_MENU_CLASSES and HERDR_MENU_NOPAUSE exist for the tests only.
set "TARGET_DIR=%LOCALAPPDATA%\herdr-context-menu"
if defined HERDR_MENU_TARGET set "TARGET_DIR=%HERDR_MENU_TARGET%"
set "CLASSES=HKCU\Software\Classes\Directory"
if defined HERDR_MENU_CLASSES set "CLASSES=%HERDR_MENU_CLASSES%"

set "FAILED="
for %%K in (HerdrHere HerdrHereClaude HerdrHereCopilot ClaudeHere CopilotHere) do (
    call :remove "%CLASSES%\Background\shell\%%K"
    call :remove "%CLASSES%\shell\%%K"
)
if exist "%TARGET_DIR%\herdr-here.ps1" del "%TARGET_DIR%\herdr-here.ps1"
if exist "%TARGET_DIR%" rmdir "%TARGET_DIR%" 2>nul

if defined FAILED (
    echo Some entries could not be removed.
    if not defined HERDR_MENU_NOPAUSE pause
    exit /b 1
)
echo Removed the right-click entries.
if not defined HERDR_MENU_NOPAUSE pause
exit /b 0

:remove
rem Deletes a key if it exists; a failed delete is reported, a missing key is not.
reg query "%~1" >nul 2>&1 || exit /b 0
reg delete "%~1" /f >nul || set "FAILED=1"
exit /b 0
