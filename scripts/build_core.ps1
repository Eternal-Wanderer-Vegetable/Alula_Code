# 构建 Rust 核心并拷贝动态库到 app/native/（Windows）
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
Push-Location $root
try {
    cargo build -p editor-core -p editor-git --release
    if ($LASTEXITCODE -ne 0) { throw "cargo build 失败" }
    New-Item -ItemType Directory -Force -Path app/native | Out-Null
    Copy-Item target/release/alula_core.dll,target/release/alula-askpass.exe app/native/ -Force
    Write-Host "OK: app/native/alula_core.dll 和 alula-askpass.exe 已就绪"
} finally {
    Pop-Location
}
