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

# 4. Before 0.2.2 the app had other names. Remove only those copies, so two never
#    sit side by side. "AbabilX Talk" itself is updated in place by the setup:
#    uninstalling it would lose "open at login" and the taskbar pin.
$oldNames = @("Ababil Talk", "AbabilX", "ababilxdesktop")
foreach ($oldName in $oldNames) {
    $entry = Get-ItemProperty "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\$oldName" -ErrorAction SilentlyContinue
    if (-not $entry.UninstallString) { continue }
    $uninstaller = $entry.UninstallString.Trim('"')
    if (-not (Test-Path -LiteralPath $uninstaller)) { continue }
    Write-Host "Removing the older $oldName..." -ForegroundColor Yellow
    $oldFolder = Split-Path -Parent $uninstaller
    # Silent; _? makes it finish before we go on, but leaves its own file behind.
    Start-Process -FilePath $uninstaller -ArgumentList "/S", "_?=$oldFolder" -Wait -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $uninstaller -Force -ErrorAction SilentlyContinue
    if (-not (Get-ChildItem -LiteralPath $oldFolder -Force -ErrorAction SilentlyContinue)) {
        Remove-Item -LiteralPath $oldFolder -Force -ErrorAction SilentlyContinue
    }
}

# 5. Install without a wizard (/S) and open the app (/R). The setup closes the
#    running app first, and opens the new one as the ordinary user.
Write-Host "🚀 Installing AbabilX Talk..." -ForegroundColor Green
try {
    $setup = Start-Process -FilePath $tempFile -ArgumentList "/S", "/R" -PassThru
    # Not -Wait: that would also wait for the app the setup opens. Reading
    # Handle keeps the exit code readable after the setup has ended.
    $null = $setup.Handle
    $setup.WaitForExit()
    if ($setup.ExitCode -ne 0) { throw "the setup stopped with code $($setup.ExitCode)" }
    Write-Host "`n✔ AbabilX Talk $($release.version) is installed.`n" -ForegroundColor Green
} catch {
    Write-Host "`n✘ AbabilX Talk was not installed: $($_.Exception.Message)`n" -ForegroundColor Red
} finally {
    Remove-Item -Path $tempFile -Force -ErrorAction SilentlyContinue
}
