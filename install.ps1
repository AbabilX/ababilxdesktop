# ==============================================================================
# AbabilX Talk (AbabilX Desktop) PowerShell Installer (Windows)
#
# Quick Run:
#   irm https://raw.githubusercontent.com/AbabilX/ababilxdesktop/main/install.ps1 | iex
# Download and check the newest file, without installing anything:
#   $env:ABABILX_DRY_RUN = "1"; irm https://raw.githubusercontent.com/AbabilX/ababilxdesktop/main/install.ps1 | iex
# ==============================================================================

$ErrorActionPreference = "Stop"

Write-Host "`n╔═══════════════════════════════════════════════════════╗" -ForegroundColor Cyan
Write-Host "║               🚀  AbabilX Talk Installer               ║" -ForegroundColor Cyan
Write-Host "╚═══════════════════════════════════════════════════════╝`n" -ForegroundColor Cyan

$dryRun = $env:ABABILX_DRY_RUN -eq "1"

# 1. Find the newest installer. There is no fallback to an older release:
#    stopping is better than putting an old build over a newer app.
$r2Base = if ($env:ABABILX_R2_BASE) { $env:ABABILX_R2_BASE } else { "https://assetsbox.ababilx.com" }
$asset = $null
try {
    $release = Invoke-RestMethod -Uri "$r2Base/desktop/release.json" -Headers @{ "Cache-Control" = "no-cache" } -UseBasicParsing -ErrorAction Stop
    # Only URLs on the same host, so the file cannot send us anywhere else.
    $asset = $release.assets |
        Where-Object { $_.platform -eq "windows" -and $_.url.StartsWith("$r2Base/desktop/v") } |
        Select-Object -First 1
} catch {
    # Offline, or release.json is missing or broken: $asset stays empty.
}
if (-not $asset) {
    Write-Host "`n✘ Could not find the latest release. Nothing was installed. Check your internet connection and try again.`n" -ForegroundColor Red
    return
}

# 2. Download BEFORE touching the installed app, so a failed download never
#    leaves the computer with no app at all.
Write-Host "⬇ Downloading the latest AbabilX Talk for Windows..." -ForegroundColor Yellow
$uniqueId = [System.Guid]::NewGuid().ToString('N').Substring(0, 8)
$tempFile = [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), "AbabilX_setup_$uniqueId.exe")
$downloaded = $false
if (Get-Command curl.exe -ErrorAction SilentlyContinue) {
    & curl.exe -fSL "$($asset.url)" -o "$tempFile" --progress-bar
    $downloaded = ($LASTEXITCODE -eq 0)
} else {
    try {
        Invoke-WebRequest -Uri $asset.url -OutFile $tempFile -UseBasicParsing -ErrorAction Stop
        $downloaded = $true
    } catch { }
}
if (-not $downloaded -or -not (Test-Path $tempFile) -or (Get-Item $tempFile).Length -le 100000) {
    Remove-Item -Path $tempFile -Force -ErrorAction SilentlyContinue
    Write-Host "`n✘ Download failed. Nothing was installed. Check your internet connection and try again.`n" -ForegroundColor Red
    return
}

# 3. Check the file, still before touching the installed app.
if ($asset.sha256) {
    $actualSha256 = (Get-FileHash -Path $tempFile -Algorithm SHA256).Hash
    # -ne ignores upper and lower case, and Get-FileHash answers in upper case.
    if ($actualSha256 -ne $asset.sha256) {
        Remove-Item -Path $tempFile -Force -ErrorAction SilentlyContinue
        Write-Host "`n✘ The downloaded file does not match its sha256. Nothing was installed. Please try again.`n" -ForegroundColor Red
        return
    }
    Write-Host "✔ Download checked (sha256)." -ForegroundColor Green
} else {
    Write-Host "⚠ This release lists no sha256, so the download was not checked." -ForegroundColor Yellow
}

if ($dryRun) {
    Remove-Item -Path $tempFile -Force -ErrorAction SilentlyContinue
    Write-Host "✔ Would install: $($asset.url)" -ForegroundColor Green
    return
}

# 4. Stop the running app so its files can be replaced.
Write-Host "⏳ Stopping running AbabilX Talk..." -ForegroundColor Yellow
Get-Process | Where-Object {
    $_.ProcessName -like "*AbabilX*" -or
    $_.ProcessName -like "*AbabilX Talk*" -or $_.ProcessName -like "*Ababil Talk*" -or
    $_.ProcessName -like "*ababilxdesktop*"
} | Stop-Process -Force -ErrorAction SilentlyContinue
Start-Sleep -Milliseconds 500

# 5. Remove an older install (AbabilX before 0.2.1) so two copies never sit side by side.
$uninstallPaths = @(
    "$env:LOCALAPPDATA\AbabilX Talk",
    "$env:LOCALAPPDATA\Ababil Talk",
    "$env:LOCALAPPDATA\AbabilX",
    "$env:LOCALAPPDATA\Programs\AbabilX",
    "$env:PROGRAMFILES\AbabilX"
)
$uninstallerExe = $null
$regKeys = @(
    "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*",
    "HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*"
)
foreach ($regPath in $regKeys) {
    $entry = Get-ItemProperty $regPath -ErrorAction SilentlyContinue |
        Where-Object { $_.DisplayName -like "*AbabilX*" -or $_.DisplayName -like "*Ababil Talk*" -or $_.DisplayName -like "*AbabilX Talk*" -or $_.PSChildName -like "*AbabilX*" } |
        Select-Object -First 1
    if ($entry -and $entry.UninstallString) {
        $cleanString = ($entry.UninstallString -replace '"','').Trim()
        if (Test-Path $cleanString) {
            $uninstallerExe = $cleanString
            break
        }
    }
}
if (-not $uninstallerExe) {
    foreach ($p in $uninstallPaths) {
        if (Test-Path "$p\uninstall.exe") {
            $uninstallerExe = "$p\uninstall.exe"
            break
        }
    }
}
if ($uninstallerExe -and (Test-Path $uninstallerExe)) {
    Write-Host "🗑️  Removing the older installation..." -ForegroundColor Yellow
    $uninstDir = Split-Path -Parent $uninstallerExe
    # NSIS uninstaller, silent; _? makes it finish before we go on.
    Start-Process -FilePath $uninstallerExe -ArgumentList "/S", "_?=$uninstDir" -Wait -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 1
}
foreach ($p in $uninstallPaths) {
    if (Test-Path $p) {
        Remove-Item -Path $p -Recurse -Force -ErrorAction SilentlyContinue
    }
}

# 6. Install silently and launch the app.
Write-Host "🚀 Installing AbabilX Talk..." -ForegroundColor Green
Start-Process -FilePath $tempFile -ArgumentList "/S" -Wait
Remove-Item -Path $tempFile -Force -ErrorAction SilentlyContinue

# NSIS installs under the product name: "AbabilX Talk" now, "Ababil Talk" from 0.2.1, AbabilX before.
$installedExe = @(
    "$env:LOCALAPPDATA\AbabilX Talk\ababilxdesktop.exe",
    "$env:LOCALAPPDATA\AbabilX Talk\AbabilX Talk.exe",
    "$env:PROGRAMFILES\AbabilX Talk\AbabilX Talk.exe",
    "$env:LOCALAPPDATA\Ababil Talk\ababilxdesktop.exe",
    "$env:LOCALAPPDATA\Ababil Talk\Ababil Talk.exe",
    "$env:LOCALAPPDATA\AbabilX\ababilxdesktop.exe",
    "$env:PROGRAMFILES\Ababil Talk\ababilxdesktop.exe",
    "$env:PROGRAMFILES\Ababil Talk\Ababil Talk.exe"
) | Where-Object { Test-Path $_ } | Select-Object -First 1
if ($installedExe) {
    Write-Host "🎉 Launching AbabilX Talk..." -ForegroundColor Green
    Start-Process -FilePath $installedExe
}

Write-Host "`n✔ AbabilX Talk installation process completed!`n" -ForegroundColor Green
