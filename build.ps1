# ===================================================================
#  build.ps1 - build solOS bootable image (Windows)
#  Run:  powershell -ExecutionPolicy Bypass -File build.ps1
# ===================================================================
param(
    [switch]$Clean
)

$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot
[Environment]::CurrentDirectory = $PSScriptRoot

$OsVersion = (Get-Content (Join-Path $PSScriptRoot "VERSION") -Raw).Trim()
$KernelDir = Join-Path $PSScriptRoot "kernel"
$KernelBuild = Join-Path $KernelDir "build.ps1"
$OutDir = Join-Path $PSScriptRoot "build"

if ($Clean) {
    Write-Host "==> Cleaning build artifacts" -ForegroundColor Cyan
    Remove-Item -Recurse -Force $OutDir -ErrorAction SilentlyContinue
    Remove-Item -Recurse -Force (Join-Path $KernelDir "build") -ErrorAction SilentlyContinue
    Remove-Item -Force (Join-Path $KernelDir "os.img") -ErrorAction SilentlyContinue
}

if (Test-Path (Join-Path $PSScriptRoot ".git")) {
    Write-Host "==> Updating git submodules" -ForegroundColor Cyan
    & git submodule update --init --recursive
    if ($LASTEXITCODE -ne 0) { throw "git submodule update failed" }
}

if (-not (Test-Path $KernelBuild)) {
    throw "kernel submodule not found. Run: git submodule update --init --recursive"
}
if (-not (Test-Path (Join-Path $KernelDir "shlang\src\lib.rs"))) {
    throw "nested shlang submodule not found. Run: git submodule update --init --recursive"
}

Write-Host "==> Building solOS $OsVersion" -ForegroundColor Cyan
& powershell -NoProfile -ExecutionPolicy Bypass -File $KernelBuild
if ($LASTEXITCODE -ne 0) { throw "kernel build failed" }

$KernelImage = Join-Path $KernelDir "os.img"
$KernelBinary = Join-Path $KernelDir "build\kernel.bin"
if (-not (Test-Path $KernelImage)) { throw "kernel/os.img was not produced" }
if (-not (Test-Path $KernelBinary)) { throw "kernel/build/kernel.bin was not produced" }

New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$OutImage = Join-Path $OutDir "solOS.img"
Copy-Item $KernelImage $OutImage -Force

function Get-ShortCommit([string]$Path) {
    try {
        $c = & git -C $Path rev-parse --short HEAD 2>$null
        if ($LASTEXITCODE -eq 0 -and $c) { return $c.Trim() }
    } catch {}
    return "unknown"
}

$KernelCommit = Get-ShortCommit $KernelDir
$ShlangCommit = Get-ShortCommit (Join-Path $PSScriptRoot "shlang")
$ImageSize = (Get-Item $OutImage).Length
$KernelSize = (Get-Item $KernelBinary).Length

$Info = @(
    "solOS $OsVersion",
    "kernel commit : $KernelCommit",
    "shlang commit : $ShlangCommit",
    "kernel binary : $KernelSize bytes",
    "image         : $ImageSize bytes",
    "image path    : build/solOS.img"
)
$Info | Set-Content -Path (Join-Path $OutDir "build-info.txt") -Encoding ASCII

Write-Host "==> Done: build\solOS.img ($ImageSize bytes)" -ForegroundColor Green
Write-Host "    solOS $OsVersion, kernel $KernelCommit, shlang $ShlangCommit" -ForegroundColor Green
Write-Host ""
Write-Host "Run:  powershell -ExecutionPolicy Bypass -File run.ps1" -ForegroundColor Yellow
