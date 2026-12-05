$ErrorActionPreference = "Stop"
$apkUrl = "https://github.com/nck600-dev/endurance_ai_flutter/releases/download/latest/EnduranceAI-latest.apk"
$outFile = "$PSScriptRoot\EnduranceAI-latest.apk"
Write-Host "Downloading latest EnduranceAI-latest.apk..." -ForegroundColor Cyan
Invoke-WebRequest -Uri $apkUrl -OutFile $outFile
Write-Host "Installing update via ADB (keeping user data)..." -ForegroundColor Yellow
adb install -r -d $outFile
Write-Host "Update complete!" -ForegroundColor Green