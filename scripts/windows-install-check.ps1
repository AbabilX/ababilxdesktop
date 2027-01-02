# Used by .github/workflows/windows-install-check.yml, see there.
$ErrorActionPreference = "Stop"

$uninstallKeys = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall"
$runKey = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Run"
$dataFolder = "$env:LOCALAPPDATA\com.mozad.ababilxdesktop"
$appFolder = "$env:LOCALAPPDATA\AbabilX Talk"
$oldSetupUrl = "https://github.com/AbabilX/ababilxdesktop/releases/download/v0.2.1/Ababil.Talk_0.2.1_x64-setup.exe"

function Assert-That([bool]$Ok, [string]$What) {
    if (-not $Ok) { throw "FAILED: $What" }
    Write-Host "ok: $What"
}

function Get-App { Get-Process ababilxdesktop -ErrorAction SilentlyContinue }

function Wait-App {
    for ($i = 0; $i -lt 100 -and -not (Get-App); $i++) { Start-Sleep -Milliseconds 200 }
}

function Get-Copies {
    @(Get-ChildItem $uninstallKeys | Get-ItemProperty | Where-Object { $_.DisplayName -match "Ababil" } |
        ForEach-Object { $_.DisplayName })
}

# The same as `irm .../install.ps1 | iex`, with the file of this commit.
function Invoke-Installer {
    $seconds = (Measure-Command {
        Get-Content "$PSScriptRoot\..\install.ps1" -Raw -Encoding UTF8 | Invoke-Expression | Out-Default
    }).TotalSeconds
    Write-Host ("took {0:n1} seconds, download included" -f $seconds)
    Wait-App
    Assert-That ((Get-Copies) -join "," -eq "AbabilX Talk") "one copy, named AbabilX Talk"
    Assert-That (@(Get-App).Count -gt 0) "the app opened by itself"
    Assert-That ((Get-App | Select-Object -First 1).Path -eq "$appFolder\ababilxdesktop.exe") "it runs from the person's own folder"
}

Write-Host "`n== An app with an old name becomes AbabilX Talk"
$oldSetup = "$env:TEMP\old-setup.exe"
Invoke-WebRequest $oldSetupUrl -OutFile $oldSetup -UseBasicParsing
Start-Process $oldSetup "/S" -Wait
Assert-That ((Get-Copies) -join "," -eq "Ababil Talk") "0.2.1 is installed under its old name"
Invoke-Installer
Assert-That (-not (Test-Path "$env:LOCALAPPDATA\Ababil Talk")) "the old folder is gone"

Write-Host "`n== An update while the app runs keeps what is the person's"
Set-Content "$dataFolder\install-check.txt" "kept"
if (-not (Test-Path $runKey)) { New-Item $runKey | Out-Null }
Set-ItemProperty $runKey -Name "AbabilX Talk" -Value "`"$appFolder\ababilxdesktop.exe`" --autostart"
$before = (Get-App | Select-Object -First 1).Id
Invoke-Installer
Assert-That (-not (Get-Process -Id $before -ErrorAction SilentlyContinue)) "the running app was closed first"
Assert-That (Test-Path "$dataFolder\install-check.txt") "its data folder was not touched"
Assert-That ([bool](Get-ItemProperty $runKey)."AbabilX Talk") "open at login is still on"

Write-Host "`n== The setup started the way the in-app updater starts it"
$setupUrl = ((Invoke-RestMethod "https://assetsbox.ababilx.com/desktop/release.json").assets |
    Where-Object platform -eq "windows").url
Invoke-WebRequest $setupUrl -OutFile "$env:TEMP\new-setup.exe" -UseBasicParsing
$before = (Get-App | Select-Object -First 1).Id
$update = Start-Process "$env:TEMP\new-setup.exe" "/P", "/UPDATE", "/R" -PassThru
$null = $update.Handle
Assert-That ($update.WaitForExit(120000) -and $update.ExitCode -eq 0) "it finished without a click"
Wait-App
Assert-That (@(Get-App).Count -gt 0 -and -not (Get-Process -Id $before -ErrorAction SilentlyContinue)) "the app was opened again"
Assert-That ((Get-Copies) -join "," -eq "AbabilX Talk") "still one copy"
Assert-That (Test-Path "$dataFolder\install-check.txt") "its data folder was not touched"

Write-Host "`n== A fresh computer"
Get-App | Stop-Process -Force
Start-Sleep 2
Start-Process "$appFolder\uninstall.exe" "/S", "_?=$appFolder" -Wait
Remove-Item $appFolder, $dataFolder -Recurse -Force -ErrorAction SilentlyContinue
Assert-That ((Get-Copies).Count -eq 0) "nothing is installed"
Invoke-Installer
Assert-That (Test-Path "$env:APPDATA\Microsoft\Windows\Start Menu\Programs\AbabilX Talk.lnk") "it is in the Start menu"
