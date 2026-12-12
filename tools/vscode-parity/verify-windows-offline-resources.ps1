param(
  [Parameter(Mandatory = $true)][string]$Bundle,
  [Parameter(Mandatory = $true)][string]$Evidence
)

$ErrorActionPreference = 'Stop'
$exe = (Resolve-Path -LiteralPath (Join-Path $Bundle 'alula_app.exe')).Path
$parent = Split-Path -Parent $exe
$evidencePath = (New-Item -ItemType Directory -Force -Path $Evidence).FullName
$profile = Join-Path $env:RUNNER_TEMP ('alula-offline-profile-' + [guid]::NewGuid())
$userHome = Join-Path $env:RUNNER_TEMP ('alula-offline-home-' + [guid]::NewGuid())
New-Item -ItemType Directory -Path $userHome | Out-Null
$rule = 'Alula release resource probe ' + [guid]::NewGuid()
$active = @(Get-NetConnectionProfile | ForEach-Object {
  if ($_.NetworkCategory -eq 'DomainAuthenticated') { 'Domain' }
  else { $_.NetworkCategory.ToString() }
} | Sort-Object -Unique)
if ($active.Count -eq 0) { throw 'Could not identify the network profiles of the Windows runner' }
$effectiveProfiles = @(Get-NetFirewallProfile -PolicyStore ActiveStore |
  Where-Object { $_.Name -in $active })
if ($effectiveProfiles.Count -ne $active.Count -or
    @($effectiveProfiles | Where-Object Enabled -ne 'True').Count) {
  throw 'Could not verify that the firewall is enabled for every active Windows network profile'
}

$stderrPath = Join-Path $evidencePath 'probe-stderr.log'
$process = $null
try {
  foreach ($direction in @('Inbound', 'Outbound')) {
    $filter = @{
      Name = "$rule $direction"
      DisplayName = "$rule $direction"
      Direction = $direction
      Action = 'Block'
      Enabled = 'True'
      Profile = 'Any'
      Program = $exe
    }
    New-NetFirewallRule @filter | Out-Null
    $effective = Get-NetFirewallRule -Name "$rule $direction" -PolicyStore ActiveStore
    $program = ($effective | Get-NetFirewallApplicationFilter).Program
    if ($effective.Action -ne 'Block' -or $effective.Enabled -ne 'True' -or $program -ne $exe) {
      throw "The installed executable's $direction firewall rule did not become active"
    }
  }
  Write-Host "Installed executable has active inbound and outbound blocks: $($active -join ', ')"
  $argsList = @('--offline-resource-probe', ('"{0}"' -f $profile), ('"{0}"' -f $evidencePath))
  $launch = @{
    FilePath = $exe
    ArgumentList = $argsList
    WorkingDirectory = $parent
    PassThru = $true
    RedirectStandardError = $stderrPath
    Environment = @{
      HOME = $userHome
      USERPROFILE = $userHome
      APPDATA = (Join-Path $userHome 'AppData/Roaming')
      LOCALAPPDATA = (Join-Path $userHome 'AppData/Local')
    }
  }
  $process = Start-Process @launch
  if (!$process.WaitForExit(110000)) { throw 'The Windows offline resource probe timed out' }
  if ($process.ExitCode -ne 0) { throw "The Windows offline resource probe exited with $($process.ExitCode)" }
} finally {
  if ($process -and !$process.HasExited) {
    Stop-Process -Id $process.Id -ErrorAction SilentlyContinue
  }
  foreach ($direction in @('Inbound', 'Outbound')) {
    $installed = Get-NetFirewallRule -Name "$rule $direction" -ErrorAction SilentlyContinue
    if ($installed) { Remove-NetFirewallRule -Name "$rule $direction" -ErrorAction Continue }
  }
  if (Test-Path -LiteralPath $stderrPath) { Get-Content -LiteralPath $stderrPath }
}
