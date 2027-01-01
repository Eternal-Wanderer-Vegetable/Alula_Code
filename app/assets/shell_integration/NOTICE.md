# Bash shell integration

The script `shellIntegration-bash.sh` is adapted from [Code OSS 1.145.0](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/common/scripts/shellIntegration-bash.sh), copyright Microsoft Corporation, under the [MIT license](LICENSE.txt). The release resource catalog records the source revision and both SHA-256 digests.

Alula preserves prompt, command, directory, DEBUG and bash-preexec hooks. It clears injected variables before starting child processes, guards interactive initialization and preserves PROMPT_COMMAND arrays. Optional environment reporting, extension activation, AI history controls, path rewrites and Insiders prompt reporting are omitted.

For manual integration, disable `terminal.integrated.shellIntegration.enabled` to turn off automatic injection and source this file from the desired interactive Bash startup file. Use the absolute path from the installed application. For example, adapt this Git Bash path to your installation.

```bash
if [[ $TERM_PROGRAM == vscode && -r '/c/Program Files/Alula Code/data/flutter_assets/assets/shell_integration/shellIntegration-bash.sh' ]]; then
    source '/c/Program Files/Alula Code/data/flutter_assets/assets/shell_integration/shellIntegration-bash.sh'
fi
```

The application never edits shell startup files. Manual reports do not carry a host-issued credential.

# PowerShell shell integration

The file `shellIntegration.ps1` adapts the [Code OSS 1.145.0 PowerShell script](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/common/scripts/shellIntegration.ps1), copyright Microsoft Corporation, under the [MIT license](LICENSE.txt). See the release resource catalog for the revision and both SHA-256 digests.

Alula supports PowerShell 5.1 and later in FullLanguage mode. It keeps the current profile, prompt and loaded line editor. Missing PSReadLine limits detection to the prompt, directory and completion status. The script avoids overwriting user key bindings. It omits extension activation, environment reporting, AI history overrides, screen reader module replacement and Insiders-only features. No PSReadLine module is redistributed.

For manual use, turn off automatic injection with `terminal.integrated.shellIntegration.enabled` and dot-source the installed script from an interactive PowerShell profile where script execution is permitted. Adapt the path to your installation.

```powershell
if ($env:TERM_PROGRAM -eq 'vscode') {
    . 'C:\Program Files\Alula Code\data\flutter_assets\assets\shell_integration\shellIntegration.ps1'
}
```
