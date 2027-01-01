# ===================================================================
#  run.ps1 - run solOS in QEMU (Windows)
#  Run:  powershell -ExecutionPolicy Bypass -File run.ps1 [-Iso]
# ===================================================================
param(
    [string]$Image = "",
    [switch]$Iso,
    [switch]$WithDebug,
    [Parameter(ValueFromRemainingArguments = $true)]
    [string[]]$ExtraArgs
)

$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot
[Environment]::CurrentDirectory = $PSScriptRoot

if (-not $Image) {
    if ($Iso) {
        $Image = Join-Path $PSScriptRoot "build\solOS.iso"
    } else {
        $Image = Join-Path $PSScriptRoot "build\solOS.img"
    }
}
if (-not (Test-Path $Image)) {
    throw "OS image not found: $Image. Build first: powershell -ExecutionPolicy Bypass -File build.ps1"
}

$qemuCmd = Get-Command "qemu-system-x86_64" -ErrorAction SilentlyContinue
if ($qemuCmd) {
    $qemu = $qemuCmd.Source
} elseif (Test-Path "C:\Program Files\qemu\qemu-system-x86_64.exe") {
    $qemu = "C:\Program Files\qemu\qemu-system-x86_64.exe"
} else {
    throw "qemu-system-x86_64.exe not found (install QEMU or add it to PATH)"
}

if ($Iso) {
    $qemuArgs = @("-cdrom", $Image, "-boot", "d")
} else {
    $qemuArgs = @("-drive", "format=raw,file=$Image")
}
if ($WithDebug) {
    $qemuArgs += @("-debugcon", "file:debug.log")
}
if ($ExtraArgs) {
    $qemuArgs += $ExtraArgs
}

if ($Iso) {
    Write-Host "==> Starting solOS ISO in QEMU: $Image" -ForegroundColor Cyan
} else {
    Write-Host "==> Starting solOS raw image in QEMU: $Image" -ForegroundColor Cyan
}
& $qemu @qemuArgs
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
