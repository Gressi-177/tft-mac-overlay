param(
    [switch]$CheckOnly,
    [switch]$BundleInstaller
)

$ErrorActionPreference = 'Stop'
$RepoRoot = Resolve-Path (Join-Path $PSScriptRoot '..')
Set-Location $RepoRoot

function Add-ToolPath([string]$Dir) {
    if ((Test-Path $Dir) -and ($env:PATH -notlike "*$Dir*")) {
        $env:PATH = "$Dir;$env:PATH"
    }
}

$WinKitBin = Get-ChildItem 'C:\Program Files (x86)\Windows Kits\10\bin' -Directory -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -match '^10\.' } | Sort-Object Name -Descending | Select-Object -First 1
if ($WinKitBin) { Add-ToolPath (Join-Path $WinKitBin.FullName 'x64') }

$MsvcDir = Get-ChildItem 'C:\Program Files (x86)\Microsoft Visual Studio\2022\*\VC\Tools\MSVC\*\bin\Hostx64\x64' -Directory -ErrorAction SilentlyContinue |
    Sort-Object FullName -Descending | Select-Object -First 1
if ($MsvcDir) { Add-ToolPath $MsvcDir.FullName }

Write-Host '[1/4] Preparing shared ESM domain & seed assets...'
node desktop/scripts/prepare-assets.mjs
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host '[2/4] Verifying RapidOCR ONNX models (SHA-256)...'
node Scripts/fetch_ocr_models.mjs
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host '[3/4] Running Rust unit tests...'
cargo test --manifest-path desktop/src-tauri/Cargo.toml
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

if ($CheckOnly) {
    Write-Host '[4/4] Building debug binary & running --verify-demo...'
    cargo build --manifest-path desktop/src-tauri/Cargo.toml
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    $Exe = Join-Path $RepoRoot 'desktop\src-tauri\target\debug\tft-overlay-desktop.exe'
    & $Exe --verify-demo
    exit $LASTEXITCODE
}

$DistDir = Join-Path $RepoRoot 'dist'
New-Item -ItemType Directory -Force -Path $DistDir | Out-Null

if ($BundleInstaller) {
    Write-Host '[4/4] Building Windows NSIS installer via Tauri v2 CLI...'
    Push-Location (Join-Path $RepoRoot 'desktop')
    try {
        npx --yes @tauri-apps/cli@2 build --bundles nsis
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    } finally { Pop-Location }

    $Bundle = Get-ChildItem 'desktop\src-tauri\target\release\bundle\nsis\*.exe', 'desktop\src-tauri\target\release\bundle\msi\*.msi' -ErrorAction SilentlyContinue |
        Select-Object -First 1
    if (-not $Bundle) { Write-Error 'Tauri Windows installer bundle not found'; exit 1 }
    $Ext = $Bundle.Extension.ToLower()
    $OutName = if ($Ext -eq '.msi') { 'TFTOverlay-Windows-x64-v5.5.0.msi' } else { 'TFTOverlay-Windows-x64-v5.5.0-setup.exe' }
    $OutFile = Join-Path $DistDir $OutName
    Copy-Item $Bundle.FullName $OutFile -Force
    $Hash = (Get-FileHash $OutFile -Algorithm SHA256).Hash.ToLower()
    Write-Host "RELEASE_WIN_PATH=$OutFile"
    Write-Host "RELEASE_WIN_SHA256=$Hash"
} else {
    Write-Host '[4/4] Building Windows release portable folder & archive...'
    Push-Location (Join-Path $RepoRoot 'desktop')
    try {
        npx --yes @tauri-apps/cli@2 build --no-bundle
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    } finally { Pop-Location }
    $StageDir = Join-Path $DistDir 'TFTOverlay-Windows-x64'
    Remove-Item $StageDir -Recurse -Force -ErrorAction SilentlyContinue
    New-Item -ItemType Directory -Force -Path $StageDir | Out-Null
    Copy-Item 'desktop\src-tauri\target\release\tft-overlay-desktop.exe' (Join-Path $StageDir 'TFTOverlay.exe') -Force
    Get-ChildItem 'desktop\src-tauri\target\release\*.dll' -ErrorAction SilentlyContinue | ForEach-Object { Copy-Item $_.FullName $StageDir -Force }
    Copy-Item 'desktop\src-tauri\resources\models' (Join-Path $StageDir 'models') -Recurse -Force
    Copy-Item 'desktop\src-tauri\resources\seeds' (Join-Path $StageDir 'seeds') -Recurse -Force
    $OutZip = Join-Path $DistDir 'TFTOverlay-Windows-x64-v5.5.0-portable.zip'
    Compress-Archive -Path (Join-Path $StageDir '*') -DestinationPath $OutZip -Force
    $Hash = (Get-FileHash $OutZip -Algorithm SHA256).Hash.ToLower()
    Write-Host "PORTABLE_DIR=$StageDir"
    Write-Host "RELEASE_WIN_PATH=$OutZip"
    Write-Host "RELEASE_WIN_SHA256=$Hash"
}
