#requires -Version 7.2
# Run in a separate process with pwsh -File. Keep the isolated profile for review.
param([Parameter(Mandatory)][string]$Executable)

$ErrorActionPreference = 'Stop'
if (!$IsWindows) { throw 'This check uses the native Windows close event' }
$exe = (Resolve-Path -LiteralPath $Executable).Path
$env:FIXTURE_GIT = (Get-Command git.exe -CommandType Application | Select-Object -First 1).Source
$env:HOME = Join-Path $env:TEMP ("alula-git20-" + [Guid]::NewGuid())
$env:FIXTURE_PID_DIR = $env:HOME
$env:GIT_CONFIG_COUNT = '0'
$ws = "$env:HOME\仓库 612😀"
$fixture = "$env:HOME\工具 😀.exe"
New-Item -ItemType Directory "$env:HOME\.alula", $ws | Out-Null
Write-Output "Evidence $env:HOME"
rustc "$PSScriptRoot\runner.rs" -o $fixture
if ($LASTEXITCODE) { throw 'Fixture compilation failed' }
$env:USERPROFILE = $env:HOME
$env:ALULA_WORKBENCH_WINDOW_OPEN = @{
    session = "$env:HOME\session.json"
    path = $ws
    kind = 'workspace'
} | ConvertTo-Json -Compress
@{
    'git.enabled' = $true
    'git.path' = $fixture
    'security.workspace.trust.enabled' = $false
} | ConvertTo-Json | Set-Content "$env:HOME\.alula\settings.json"

function Invoke-FixtureGit {
    & $env:FIXTURE_GIT -C $ws @args
    if ($LASTEXITCODE) { throw 'Fixture Git command failed' }
}

function Get-FixtureState {
    Invoke-FixtureGit rev-parse HEAD
    Invoke-FixtureGit write-tree
    Invoke-FixtureGit hash-object '路径 A😀.txt'
}

function Wait-FixturePair {
    $until = (Get-Date).AddSeconds(15)
    do {
        foreach ($file in Get-ChildItem $env:HOME -Filter 'request-*') {
            $text = Get-Content -LiteralPath $file.FullName -Raw
            if (!$text) { continue }
            $ids = @([int]$file.Name.Substring(8), [int]$text)
            if (@(Get-Process -Id $ids -ErrorAction SilentlyContinue).Count -eq 2) {
                return $ids
            }
        }
        Start-Sleep -Milliseconds 80
    } while ((Get-Date) -lt $until)
    throw 'Expected a live status process and its descendant'
}

function Wait-FixtureExit($ids, [int]$seconds) {
    $elapsed = [Diagnostics.Stopwatch]::StartNew()
    while (Get-Process -Id $ids -ErrorAction SilentlyContinue) {
        if ($elapsed.Elapsed.TotalSeconds -gt $seconds) { throw "Still running $ids" }
        Start-Sleep -Milliseconds 60
    }
    Write-Output "Reaped $ids in $($elapsed.ElapsedMilliseconds) ms"
}

Invoke-FixtureGit init -qb main
Set-Content "$ws\路径 A😀.txt" "👩‍💻 é" -Encoding utf8BOM
Invoke-FixtureGit add .
Invoke-FixtureGit -c user.email=runner@example.invalid -c user.name=Test commit -qm init
Add-Content "$ws\路径 A😀.txt" dirty
$before = Get-FixtureState
Set-Content "$ws\.git\runner-mode" 'slow'
$app = Start-Process -FilePath $exe -WindowStyle Hidden -PassThru
try {
    $first = Wait-FixturePair
    $watch = [Diagnostics.Stopwatch]::StartNew()
    Wait-FixtureExit $first 19
    if ($watch.Elapsed.TotalSeconds -lt 12) { throw 'Query superseded before timeout' }
    if (Compare-Object $before (Get-FixtureState)) { throw 'Repository changed' }
    Write-Output "HEAD index blob $before"
    Add-Content "$ws\路径 A😀.txt" wake
    $second = Wait-FixturePair
    Start-Sleep -Milliseconds 350
    $app.Refresh()
    if (@(Get-Process -Id $second -ErrorAction SilentlyContinue).Count -ne 2) {
        throw 'Query superseded before close'
    }
    $close = [Diagnostics.Stopwatch]::StartNew()
    if (!$app.CloseMainWindow()) { throw 'Failed to send native close' }
    Wait-FixtureExit $second 5
    if (!$app.WaitForExit(5000) -or $app.ExitCode -ne 0) { throw 'Window did not exit cleanly' }
    Write-Output "Window closed in $($close.ElapsedMilliseconds) ms"
    foreach ($file in Get-ChildItem $env:HOME -Filter 'request-*') {
        $pair = @([int]$file.Name.Substring(8), [int](Get-Content $file.FullName -Raw))
        if (Get-Process -Id $pair -ErrorAction SilentlyContinue) { throw "Leaked $pair" }
    }
} finally {
    if (!$app.HasExited) {
        $app.CloseMainWindow() | Out-Null
        if (!$app.WaitForExit(4000)) { Stop-Process -InputObject $app }
    }
}
