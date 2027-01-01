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

# ---------- WSL (for Linux image tools on Windows) ----------
$HaveWsl = [bool](Get-Command "wsl" -ErrorAction SilentlyContinue)
$WslRoot = $null
if ($HaveWsl) {
    $WslPathArg = $PSScriptRoot -replace '\\', '/'
    $WslRoot = (& wsl -e wslpath -u $WslPathArg 2>$null).Trim()
    if ($LASTEXITCODE -ne 0 -or -not $WslRoot) { $HaveWsl = $false }
}

# ---------- UEFI GPT/ESP image ----------
$UefiPath = Join-Path $OutDir "solOS-uefi.img"
$UefiSize = 0
$UefiToolsOk = $false
if ($HaveWsl) {
    $uefiCheck = & wsl -e sh -c "command -v sgdisk && command -v mkfs.fat && command -v mcopy" 2>$null
    if ($LASTEXITCODE -eq 0 -and $uefiCheck) { $UefiToolsOk = $true }
}
if ($UefiToolsOk) {
    Write-Host "==> Building UEFI GPT/ESP image" -ForegroundColor Cyan
    & wsl -e bash "$WslRoot/tools/make_uefi_img.sh"
    if ($LASTEXITCODE -ne 0) { throw "UEFI image build failed (make_uefi_img.sh via WSL)" }
    if (-not (Test-Path $UefiPath)) { throw "UEFI image was not produced: $UefiPath" }
    $UefiSize = (Get-Item $UefiPath).Length
    Write-Host "==> Done: build\solOS-uefi.img ($UefiSize bytes)" -ForegroundColor Green
} else {
    Write-Warning "UEFI image skipped: WSL with sgdisk, dosfstools and mtools is required"
}

# ---------- ISO (El Torito floppy emulation) ----------
$IsoPath = Join-Path $OutDir "solOS.iso"
$IsoSize = 0
$UseWsl = $false
$HaveXorriso = [bool](Get-Command "xorriso" -ErrorAction SilentlyContinue)
if (-not $HaveXorriso -and $HaveWsl) {
    $wslCheck = & wsl -e sh -c "command -v xorriso" 2>$null
    if ($LASTEXITCODE -eq 0 -and $wslCheck) {
        $HaveXorriso = $true
        $UseWsl = $true
    }
}

if ($HaveXorriso) {
    if ($UseWsl) {
        & wsl -e bash "$WslRoot/tools/make_iso.sh"
        if ($LASTEXITCODE -ne 0) { throw "ISO build failed (make_iso.sh via WSL)" }
    } else {
        $Stage = Join-Path $OutDir "iso-root"
        Remove-Item -Recurse -Force $Stage -ErrorAction SilentlyContinue
        New-Item -ItemType Directory -Force -Path $Stage | Out-Null
        Copy-Item $KernelImage (Join-Path $Stage "boot.img") -Force
        $fs = [System.IO.File]::Open((Join-Path $Stage "boot.img"), [System.IO.FileMode]::Open)
        $fs.SetLength(1440 * 1024)
        $fs.Close()
        Copy-Item (Join-Path $PSScriptRoot "VERSION") (Join-Path $Stage "VERSION") -Force
        Copy-Item (Join-Path $PSScriptRoot "README.md") (Join-Path $Stage "README.md") -Force
        Copy-Item (Join-Path $PSScriptRoot "LICENSE") (Join-Path $Stage "LICENSE") -Force
        & xorriso -as mkisofs -o $IsoPath -V "SOLOS" -b boot.img $Stage | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "xorriso failed" }
        Remove-Item -Recurse -Force $Stage -ErrorAction SilentlyContinue

        # Make ISO hybrid-bootable from USB (Legacy BIOS): install MBR boot
        # sector and append the kernel payload at a known LBA.
        $IsoBytes = [System.IO.File]::ReadAllBytes($IsoPath)
        $ImgBytes = [System.IO.File]::ReadAllBytes($KernelImage)
        if (($IsoBytes.Length % 2048) -ne 0) {
            $Pad = 2048 - ($IsoBytes.Length % 2048)
            $Padded = New-Object byte[] ($IsoBytes.Length + $Pad)
            [Array]::Copy($IsoBytes, 0, $Padded, 0, $IsoBytes.Length)
            $IsoBytes = $Padded
        }
        $PayloadSize = 256 * 512
        $Payload = New-Object byte[] $PayloadSize
        $CopyLen = [Math]::Min($PayloadSize, $ImgBytes.Length - 1024)
        [Array]::Copy($ImgBytes, 1024, $Payload, 0, $CopyLen)
        $KernelLba = [int]($IsoBytes.Length / 512)
        $Boot = New-Object byte[] 512
        [Array]::Copy($ImgBytes, 0, $Boot, 0, 512)
        $Patched = $false
        for ($i = 0; $i -le 512 - 6; $i++) {
            if ($Boot[$i] -eq 0xC7 -and $Boot[$i+1] -eq 0x06 -and $Boot[$i+4] -eq 0x02 -and $Boot[$i+5] -eq 0x00) {
                $LbaBytes = [BitConverter]::GetBytes([uint16]$KernelLba)
                [Array]::Copy($LbaBytes, 0, $Boot, $i + 4, 2)
                $Patched = $true
                break
            }
        }
        if (-not $Patched) { throw "Could not locate KERNEL_LBA_START in boot sector" }
        $TotalSectors = [uint32](($IsoBytes.Length + $Payload.Length) / 512)
        [Array]::Copy([BitConverter]::GetBytes([uint32]1), 0, $Boot, 454, 4)
        [Array]::Copy([BitConverter]::GetBytes([uint32]($TotalSectors - 1)), 0, $Boot, 458, 4)
        [Array]::Copy($Boot, 0, $IsoBytes, 0, 512)
        $OutIso = New-Object byte[] ($IsoBytes.Length + $Payload.Length)
        [Array]::Copy($IsoBytes, 0, $OutIso, 0, $IsoBytes.Length)
        [Array]::Copy($Payload, 0, $OutIso, $IsoBytes.Length, $Payload.Length)
        [System.IO.File]::WriteAllBytes($IsoPath, $OutIso)
    }
    if (-not (Test-Path $IsoPath)) { throw "ISO was not produced: $IsoPath" }
    $IsoSize = (Get-Item $IsoPath).Length
    Write-Host "==> Done: build\solOS.iso ($IsoSize bytes)" -ForegroundColor Green
} else {
    Write-Warning "xorriso not found (native or WSL) - ISO build skipped"
}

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
if (Test-Path $UefiPath) {
    $Info += "uefi image    : $UefiSize bytes"
    $Info += "uefi path     : build/solOS-uefi.img"
}
if (Test-Path $IsoPath) {
    $Info += "iso           : $IsoSize bytes"
    $Info += "iso path      : build/solOS.iso"
}
$Info | Set-Content -Path (Join-Path $OutDir "build-info.txt") -Encoding ASCII

Write-Host "==> Done: build\solOS.img ($ImageSize bytes)" -ForegroundColor Green
if (Test-Path $UefiPath) { Write-Host "==> Done: build\solOS-uefi.img ($UefiSize bytes)" -ForegroundColor Green }
Write-Host "    solOS $OsVersion, kernel $KernelCommit, shlang $ShlangCommit" -ForegroundColor Green
Write-Host ""
Write-Host "Run BIOS: powershell -ExecutionPolicy Bypass -File run.ps1" -ForegroundColor Yellow
Write-Host "Run UEFI: powershell -ExecutionPolicy Bypass -File run.ps1 -Uefi" -ForegroundColor Yellow
