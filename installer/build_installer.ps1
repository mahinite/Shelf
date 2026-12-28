#!/usr/bin/env pwsh
<#
.SYNOPSIS
Builds the Shelf Windows installer using Inno Setup.

.DESCRIPTION
Reads the version from pubspec.yaml, builds the Flutter Windows release,
copies the VC++ runtime DLLs, and compiles the installer with Inno Setup.

.REQUIREMENTS
- Visual Studio 2022+ with C++ workload
- Inno Setup 6
- Flutter SDK in PATH
- .env file with publishable keys only

.PARAMETER ISCCPath
Path to ISCC.exe if not in PATH.

.PARAMETER VCRedistPath
Path to the VC++ runtime DLL directory.
Automatically detected when omitted.

.EXAMPLE
.\build_installer.ps1

.EXAMPLE
.\build_installer.ps1 -ISCCPath "C:\Program Files (x86)\Inno Setup 6\ISCC.exe"
#>

param(
    [string]$ISCCPath = "ISCC.exe",
    [string]$VCRedistPath = ""
)

$ErrorActionPreference = "Stop"

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Definition
$projectRoot = Split-Path -Parent $scriptDir

Write-Host "=== Shelf Windows Installer Build ===" -ForegroundColor Cyan
Write-Host "Project root: $projectRoot"

# 1. Read version from pubspec.yaml

$pubspecPath = Join-Path $projectRoot "pubspec.yaml"

if (-not (Test-Path $pubspecPath)) {
    throw "pubspec.yaml not found at $pubspecPath"
}

$pubspecContent = Get-Content $pubspecPath -Raw
$versionMatch = [regex]::Match($pubspecContent, '(?m)^version:\s*([0-9]+\.[0-9]+\.[0-9]+(?:-[0-9A-Za-z.-]+)?)(?:\+[0-9A-Za-z.-]+)?\s*$')

if (-not $versionMatch.Success) {
    throw "Could not parse version from pubspec.yaml"
}

$version = $versionMatch.Groups[1].Value.Trim()

Write-Host "App version: $version" -ForegroundColor Green

# 2. Build Flutter Windows Release

Write-Host "`n=== Building Flutter Windows Release ===" -ForegroundColor Cyan

Push-Location $projectRoot

try {
    flutter build windows --release

    if ($LASTEXITCODE -ne 0) {
        throw "Flutter Windows build failed."
    }
} finally {
    Pop-Location
}

$releaseDir = Join-Path $projectRoot "build\windows\x64\runner\Release"

if (-not (Test-Path $releaseDir)) {
    throw "Release directory not found: $releaseDir"
}

Write-Host "Release build output: $releaseDir" -ForegroundColor Green

# 3. Locate VC++ runtime DLLs

if (-not $VCRedistPath) {
    $vsPaths = @(
        "C:\Program Files\Microsoft Visual Studio\18\Community\VC\Redist\MSVC\*x64\Microsoft.VC145.CRT",
        "C:\Program Files\Microsoft Visual Studio\18\Professional\VC\Redist\MSVC\*x64\Microsoft.VC145.CRT",
        "C:\Program Files\Microsoft Visual Studio\18\Enterprise\VC\Redist\MSVC\*x64\Microsoft.VC145.CRT",
        "C:\Program Files\Microsoft Visual Studio\17\Community\VC\Redist\MSVC\*x64\Microsoft.VC143.CRT",
        "C:\Program Files\Microsoft Visual Studio\17\Professional\VC\Redist\MSVC\*x64\Microsoft.VC143.CRT",
        "C:\Program Files\Microsoft Visual Studio\17\Enterprise\VC\Redist\MSVC\*x64\Microsoft.VC143.CRT"
    )

    foreach ($pattern in $vsPaths) {
        $matches = Get-ChildItem $pattern -ErrorAction SilentlyContinue |
            Sort-Object FullName -Descending

        if ($matches.Count -gt 0) {
            $VCRedistPath = $matches[0].FullName
            Write-Host "Auto-detected VC++ Redist: $VCRedistPath" -ForegroundColor Green
            break
        }
    }
}

if (-not $VCRedistPath -or -not (Test-Path $VCRedistPath)) {
    throw "VC++ Redist path not found. Specify with -VCRedistPath."
}

$requiredDlls = @(
    "msvcp140.dll",
    "vcruntime140.dll",
    "vcruntime140_1.dll"
)

foreach ($dll in $requiredDlls) {
    $dllPath = Join-Path $VCRedistPath $dll

    if (-not (Test-Path $dllPath)) {
        throw "Required DLL not found: $dllPath"
    }
}

# 4. Prepare staging directory

$stagingDir = Join-Path $projectRoot "build\staging"

if (Test-Path $stagingDir) {
    Remove-Item -LiteralPath $stagingDir -Recurse -Force
}

New-Item -ItemType Directory -Path $stagingDir | Out-Null

Write-Host "`n=== Copying release files to staging ===" -ForegroundColor Cyan

Copy-Item -Path (Join-Path $releaseDir "*") `
    -Destination $stagingDir -Recurse -Force

Write-Host "=== Copying VC++ runtime DLLs ===" -ForegroundColor Cyan

foreach ($dll in $requiredDlls) {
    $src = Join-Path $VCRedistPath $dll
    $dst = Join-Path $stagingDir $dll

    Copy-Item -LiteralPath $src -Destination $dst -Force

    Write-Host "  Copied $dll"
}

# 5. Compile Inno Setup installer

$issPath = Join-Path $scriptDir "Shelf.iss"

if (-not (Test-Path $issPath)) {
    throw "Shelf.iss not found at $issPath"
}

$outputDir = Join-Path $projectRoot "build\installer"

if (-not (Test-Path $outputDir)) {
    New-Item -ItemType Directory -Path $outputDir | Out-Null
}

$outputBaseName = "Shelf-Setup-$version"
$outputExe = "$outputBaseName.exe"

Write-Host "`n=== Running Inno Setup ===" -ForegroundColor Cyan
Write-Host "ISCC: $ISCCPath"
Write-Host "Script: $issPath"
Write-Host "Output: $outputDir\$outputExe"

$isccArgs = @(
    "/DAppVersion=$version",
    "/O$outputDir",
    "/F$outputBaseName",
    $issPath
)

& $ISCCPath @isccArgs

if ($LASTEXITCODE -ne 0) {
    throw "Inno Setup failed with exit code $LASTEXITCODE"
}

$installerPath = Join-Path $outputDir $outputExe

if (-not (Test-Path $installerPath)) {
    throw "Installer output not found: $installerPath"
}

$finalSize = (Get-Item -LiteralPath $installerPath).Length

Write-Host "`n=== Installer created successfully ===" -ForegroundColor Green
Write-Host "Output: $installerPath"
Write-Host "Size: $([math]::Round($finalSize / 1MB, 2)) MB"