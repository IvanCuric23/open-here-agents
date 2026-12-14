<#
.SYNOPSIS
    Opens a folder as a new space in the running Herdr desktop app window.

.DESCRIPTION
    Called by the Explorer right-click entries that install.cmd registers.
    Adds one space to the open Herdr window (herdr-app do space.new); it never opens a second window.
    When no window is open, it starts herdr-app and retries until the window answers.

.PARAMETER Folder
    The folder the new space's terminals start in. Explorer passes it as %V.

.PARAMETER Agent
    Also start a coding agent in the new space's first terminal: claude (Claude Code) or copilot (GitHub Copilot CLI).
    Leave it out for a plain terminal.

.PARAMETER DryRun
    Print the herdr-app command line instead of running it. Used by the tests.

.EXAMPLE
    .\herdr-here.ps1 -Agent claude -Folder C:\code\app
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$Folder,

    [ValidateSet('claude', 'copilot')]
    [string]$Agent,

    [switch]$DryRun
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# How long to wait for a freshly started window to accept commands.
$StartupTimeoutSeconds = 30
$RetryIntervalMilliseconds = 1000
# How long one herdr-app call may take before it is treated as hung.
$CallTimeoutMilliseconds = 15000
# herdr-app's exit code when no window is listening (a bad command exits 1 with a JSON error).
$NoWindowExitCode = 2

function ConvertTo-CommandLineArgument {
    <# Quotes one argument for a Windows command line (MSVCRT / Rust std parsing rules). #>
    param([Parameter(Mandatory = $true)][AllowEmptyString()][string]$Value)

    if ($Value -ne '' -and $Value -notmatch '[\s"]') {
        return $Value
    }
    $builder = New-Object System.Text.StringBuilder
    [void]$builder.Append('"')
    $backslashes = 0
    foreach ($char in $Value.ToCharArray()) {
        if ($char -eq '\') {
            $backslashes++
            continue
        }
        if ($char -eq '"') {
            # Backslashes before a quote are doubled, and the quote itself is escaped.
            [void]$builder.Append('\', 2 * $backslashes + 1)
        }
        elseif ($backslashes -gt 0) {
            [void]$builder.Append('\', $backslashes)
        }
        $backslashes = 0
        [void]$builder.Append($char)
    }
    # Backslashes before the closing quote are doubled so they do not escape it.
    [void]$builder.Append('\', 2 * $backslashes)
    [void]$builder.Append('"')
    return $builder.ToString()
}

function Resolve-HerdrApp {
    <# Finds herdr-app.exe: PATH first, then the per-user install folder. #>
    $command = Get-Command 'herdr-app' -CommandType Application -ErrorAction SilentlyContinue |
        Where-Object { $_.Source -like '*.exe' } |
        Select-Object -First 1
    if ($command) {
        return $command.Source
    }
    $default = Join-Path $env:LOCALAPPDATA 'Programs\herdr-app\herdr-app.exe'
    if (Test-Path -LiteralPath $default -PathType Leaf) {
        return $default
    }
    throw 'herdr-app.exe was not found on PATH or in the per-user install folder. Install the Herdr desktop app first.'
}

function Resolve-SpaceFolder {
    <# Normalises the folder Explorer passed and checks that it exists. #>
    param([Parameter(Mandatory = $true)][string]$Path)

    # A drive root arrives as "C:\" and the backslash escapes the closing quote, leaving C:".
    $clean = $Path.Trim().TrimEnd('"')
    if ($clean -match '^[A-Za-z]:$') {
        $clean += '\'
    }
    if (-not (Test-Path -LiteralPath $clean -PathType Container)) {
        throw "Folder not found: $clean"
    }
    return (Resolve-Path -LiteralPath $clean).ProviderPath
}

function Get-SpaceName {
    <# The space is named after the folder; a drive root is named after the drive. #>
    param([Parameter(Mandatory = $true)][string]$Path)

    # .NET, not Split-Path: no wildcard handling of [ ] in folder names.
    $leaf = [System.IO.Path]::GetFileName($Path.TrimEnd('\'))
    if ([string]::IsNullOrWhiteSpace($leaf) -or $leaf -match '^[A-Za-z]:\\?$') {
        return $Path.Substring(0, 2)
    }
    return $leaf
}

function Invoke-HerdrApp {
    <# Runs herdr-app with a prepared command line; returns exit code and output. #>
    param(
        [Parameter(Mandatory = $true)][string]$Executable,
        [Parameter(Mandatory = $true)][string]$Arguments
    )
    $startInfo = New-Object System.Diagnostics.ProcessStartInfo
    $startInfo.FileName = $Executable
    $startInfo.Arguments = $Arguments
    $startInfo.UseShellExecute = $false
    $startInfo.CreateNoWindow = $true
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true
    $process = [System.Diagnostics.Process]::Start($startInfo)
    # Read both streams asynchronously so a full pipe cannot block, and bound the wait.
    $stdoutTask = $process.StandardOutput.ReadToEndAsync()
    $stderrTask = $process.StandardError.ReadToEndAsync()
    if (-not $process.WaitForExit($CallTimeoutMilliseconds)) {
        try { $process.Kill() } catch { }
        throw "herdr-app did not answer within $($CallTimeoutMilliseconds / 1000) seconds."
    }
    $process.WaitForExit()
    return [pscustomobject]@{
        ExitCode = $process.ExitCode
        Output   = ($stdoutTask.Result + $stderrTask.Result).Trim()
    }
}

function Show-Error {
    <# Explorer starts this script hidden, so errors are shown in a message box. #>
    param([Parameter(Mandatory = $true)][string]$Message)
    try {
        Add-Type -AssemblyName System.Windows.Forms
        [void][System.Windows.Forms.MessageBox]::Show($Message, 'Open in Herdr', 'OK', 'Error')
    }
    catch {
        Write-Error $Message
    }
}

try {
    $spaceFolder = Resolve-SpaceFolder -Path $Folder
    $spaceName = Get-SpaceName -Path $spaceFolder

    $argumentList = @('do', 'space.new', '--name', $spaceName, '--folder', $spaceFolder)
    if ($Agent) {
        # The value is the program herdr-app starts; ValidateSet keeps it to known names.
        $argumentList += @('--argv', ('["{0}"]' -f $Agent))
    }
    $commandLine = ($argumentList | ForEach-Object { ConvertTo-CommandLineArgument -Value $_ }) -join ' '

    if ($DryRun) {
        Write-Output $commandLine
        return
    }

    $herdrApp = Resolve-HerdrApp
    $result = Invoke-HerdrApp -Executable $herdrApp -Arguments $commandLine
    if ($result.ExitCode -eq 0) {
        return
    }
    if ($result.ExitCode -ne $NoWindowExitCode) {
        # The window answered and refused the command: starting another window would not help.
        throw "Herdr refused the new space.`n`n$($result.Output)"
    }

    # No window is open: start one, then retry while it is still coming up.
    Start-Process -FilePath $herdrApp | Out-Null
    $deadline = (Get-Date).AddSeconds($StartupTimeoutSeconds)
    while ((Get-Date) -lt $deadline) {
        Start-Sleep -Milliseconds $RetryIntervalMilliseconds
        $result = Invoke-HerdrApp -Executable $herdrApp -Arguments $commandLine
        if ($result.ExitCode -eq 0) {
            return
        }
        if ($result.ExitCode -ne $NoWindowExitCode) {
            throw "Herdr refused the new space.`n`n$($result.Output)"
        }
    }
    throw "Herdr did not open a window within $StartupTimeoutSeconds seconds.`n`nLast answer from herdr-app:`n$($result.Output)"
}
catch {
    if ($DryRun) {
        throw
    }
    Show-Error -Message $_.Exception.Message
    exit 1
}
