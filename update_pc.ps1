$ErrorActionPreference = "Stop"
$apkUrl = "https://github.com/nck600-dev/endurance_ai_flutter/releases/download/latest/EnduranceAI-latest.apk"
$outFile = "$PSScriptRoot\EnduranceAI-latest.apk"

Write-Host "正在從 GitHub Releases 下載最新 EnduranceAI-latest.apk..." -ForegroundColor Cyan
Invoke-WebRequest -Uri $apkUrl -OutFile $outFile

Write-Host "正在透過 ADB 覆蓋更新已連接的裝置或模擬器..." -ForegroundColor Yellow
adb install -r -d $outFile
Write-Host "✅ 更新完成！所有設定與快取資料皆已保留。" -ForegroundColor Green