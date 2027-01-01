# ---------------------------------------------------------------------------------------------
#   Copyright (c) Microsoft Corporation. All rights reserved.
#   Licensed under the MIT License. See License.txt in the project root for license information.
# ---------------------------------------------------------------------------------------------

# Alula Code adaptation. See NOTICE.md and LICENSE.txt in this directory.
# Use the existing host's profile, language mode and loaded line editor.
if ($PSVersionTable.PSVersion -lt [version]'5.1' -or
    $ExecutionContext.SessionState.LanguageMode -ne 'FullLanguage' -or
    (Test-Path variable:global:__VSCodeState) -or
    -not (Test-Path function:prompt)) {
    $env:VSCODE_NONCE = $null
    $env:VSCODE_INJECTION = $null
    return
}

$Global:__VSCodeState = @{
    OriginalPrompt = $function:Prompt
    LastHistoryId = -1
    IsInExecution = $false
    Nonce = $env:VSCODE_NONCE
    HasPSReadLine = $false
    IsWindows10 = [Environment]::OSVersion.Platform -eq 'Win32NT' -and
        [Environment]::OSVersion.Version.Major -eq 10 -and
        [Environment]::OSVersion.Version.Build -lt 22000
}
$env:VSCODE_NONCE = $null
$env:VSCODE_INJECTION = $null

function Global:__VSCode-Escape-Value([string]$value) {
    # NOTE: In PowerShell v6.1+, this can be written `$value -replace '…', { … }` instead of `[regex]::Replace`.
    # Replace any non-alphanumeric characters.
    [regex]::Replace($value, "[$([char]0x00)-$([char]0x1f)\\\n;]", { param($match)
            # Encode the (ascii) matches as `\x<hex>`
            -Join (
                [System.Text.Encoding]::UTF8.GetBytes($match.Value) | ForEach-Object { '\x{0:x2}' -f $_ }
            )
        })
}

function Global:Prompt() {
    $FakeCode = [int]!$global:?
    # NOTE: We disable strict mode for the scope of this function because it unhelpfully throws an
    # error when $LastHistoryEntry is null, and is not otherwise useful.
    Set-StrictMode -Off
    $LastHistoryEntry = Get-History -Count 1
    $Result = ""
    # Skip finishing the command if the first command has not yet started or an execution has not
    # yet begun
    if ($Global:__VSCodeState.LastHistoryId -ne -1 -and ($Global:__VSCodeState.HasPSReadLine -eq $false -or $Global:__VSCodeState.IsInExecution -eq $true)) {
        $Global:__VSCodeState.IsInExecution = $false
        if ($LastHistoryEntry.Id -eq $Global:__VSCodeState.LastHistoryId) {
            # Don't provide a command line or exit code if there was no history entry (eg. ctrl+c, enter on no command)
            $Result += "$([char]0x1b)]633;D`a"
        }
        else {
            # Command finished exit code
            # OSC 633 ; D [; <ExitCode>] ST
            $Result += "$([char]0x1b)]633;D;$FakeCode`a"
        }
    }
    # Prompt started
    # OSC 633 ; A ST
    $Result += "$([char]0x1b)]633;A`a"
    # Current working directory
    # OSC 633 ; <Property>=<Value> ST
    $Result += if ($pwd.Provider.Name -eq 'FileSystem') { "$([char]0x1b)]633;P;Cwd=$(__VSCode-Escape-Value $pwd.ProviderPath)`a" }

    # Before running the original prompt, put $? back to what it was:
    if ($FakeCode -ne 0) {
        Write-Error "failure" -ea ignore
    }
    # Run the original prompt
    $OriginalPrompt = $Global:__VSCodeState.OriginalPrompt.Invoke()
    $Result += $OriginalPrompt

    # Write command started
    $Result += "$([char]0x1b)]633;B`a"
    $Global:__VSCodeState.LastHistoryId = $LastHistoryEntry.Id
    return $Result
}

# Report prompt type
if ($env:STARSHIP_SESSION_KEY) {
    [Console]::Write("$([char]0x1b)]633;P;PromptType=starship`a")
}
elseif ($env:POSH_SESSION_ID) {
    [Console]::Write("$([char]0x1b)]633;P;PromptType=oh-my-posh`a")
}
elseif ((Test-Path variable:global:GitPromptSettings) -and $Global:GitPromptSettings) {
    [Console]::Write("$([char]0x1b)]633;P;PromptType=posh-git`a")
}

# Do not load or replace a user's line editor. Older modules and custom
# hosts may omit the console read function or individual option cmdlets.
if ((Get-Module PSReadLine) -and (Test-Path function:PSConsoleHostReadLine)) {
    $Global:__VSCodeState.HasPSReadLine = $true
    [Console]::Write("$([char]0x1b)]633;P;HasRichCommandDetection=True`a")

    $Global:__VSCodeState.OriginalPSConsoleHostReadLine = $function:PSConsoleHostReadLine
    function Global:PSConsoleHostReadLine {
        $CommandLine = $Global:__VSCodeState.OriginalPSConsoleHostReadLine.Invoke()
        $Global:__VSCodeState.IsInExecution = $true

        # Command line
        # OSC 633 ; E [; <CommandLine> [; <Nonce>]] ST
        $Result = "$([char]0x1b)]633;E;"
        $Result += $(__VSCode-Escape-Value $CommandLine)
        # Only send the nonce if the OS is not Windows 10 as it seems to echo to the terminal
        # sometimes
        if ($Global:__VSCodeState.IsWindows10 -eq $false) {
            $Result += ";$($Global:__VSCodeState.Nonce)"
        }
        $Result += "`a"

        # Command executed
        # OSC 633 ; C ST
        $Result += "$([char]0x1b)]633;C`a"

        # Write command executed sequence directly to Console to avoid the new line from Write-Host
        [Console]::Write($Result)

        $CommandLine
    }

    try {
        $Global:__VSCodeState.ContinuationPrompt = (PSReadLine\Get-PSReadLineOption -ErrorAction Stop).ContinuationPrompt
        if ($Global:__VSCodeState.ContinuationPrompt) {
            [Console]::Write("$([char]0x1b)]633;P;ContinuationPrompt=$(__VSCode-Escape-Value $Global:__VSCodeState.ContinuationPrompt)`a")
        }
    } catch {
        # Keep the original input function usable if an option is unavailable.
    }

    # Query the bound list once. Windows PowerShell ships PSReadLine 2.0
    # without -Chord on Get-PSReadLineKeyHandler. Preserve existing bindings
    # and never replace an existing F12 action or user script block.
    & {
        try {
            $bound = @(PSReadLine\Get-PSReadLineKeyHandler -Bound -ErrorAction Stop)
            if ($bound.Key -contains 'F12') { return }
            $aliases = @{
                'Ctrl+Spacebar' = 'F12,a'
                'Alt+Spacebar' = 'F12,b'
                'Shift+Enter' = 'F12,c'
                'Shift+End' = 'F12,d'
            }
            foreach ($key in $aliases.Keys) {
                $target = $aliases[$key]
                if ($bound.Key -contains $target) { continue }
                $handler = $bound | Where-Object { $_.Key -eq $key } | Select-Object -First 1
                if ($handler -and $handler.Function -and $handler.Function -ne 'CustomAction') {
                    try {
                        PSReadLine\Set-PSReadLineKeyHandler -Chord $target -Function $handler.Function -ErrorAction Stop
                    } catch {
                        # Only built-in actions supported by this PSReadLine are mirrored.
                    }
                }
            }
        } catch {
            # Older and partial line editors keep their original bindings.
        }
    }
}

# Set IsWindows property
if ($PSVersionTable.PSVersion -lt "6.0") {
    # Windows PowerShell is only available on Windows
    [Console]::Write("$([char]0x1b)]633;P;IsWindows=$true`a")
}
else {
    [Console]::Write("$([char]0x1b)]633;P;IsWindows=$IsWindows`a")
}
