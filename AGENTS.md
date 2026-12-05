# EnduranceAI Cross-Platform (Flutter) 開發交接規格書

## 1. 專案背景與環境現況
- **框架**：Flutter (Dart 3.4+)，目標同時產出 **Android** 與 **iOS** 雙平台（個人開發者名義上架）。
- **環境說明**：本機為 Windows 且尚未安裝實體 iPhone；若本機尚無 `android/` 或 `ios/` 原生目錄，請先執行 `flutter create --org com.endurance.ai --platforms=android,ios .` 補齊平台外殼，或直接透過 `.github/workflows/build_cross_platform.yml` 在雲端建置。
- **核心功能**：
  1. **運動動態（Feed）**：支援 Strava 授權/網頁同步，顯示距離、配速/均速、時間、爬升、心率、步頻、裝備（跑鞋/單車）、記錄裝置（手錶）與活動說明，並以 `flutter_map` + OpenStreetMap 繪製 GPS 軌跡；點擊卡片進入全螢幕單趟詳情頁。
  2. **即時追蹤（LiveTrack）**：按下「開始運動並即時分享位置」啟動背景 GPS 定位串流（Android 前景通知服務 `foregroundServiceType="location"` / iOS `UIBackgroundModes: location`），定時 POST 座標至後端 PHP API（`live_api.php`），並自動產生親友免裝 App 即可觀看的網頁連結（`live.php?id=xxx`）。
  3. **月報表（Calendar）**：Mon～Sun 週曆排版，最右側附「週記」欄位統計該週跑步與單車里程，底部顯示當月總累計公里數，點擊有紀錄的日期展開當日明細。
  4. **AI 教練（AI Coach）**：底部導覽列使用自繪「計時碼錶（Stopwatch）」向量圖示（**嚴禁使用大腦 🧠 Emoji**）。由使用者於設定頁自行貼入 Gemini API Key（存於 `shared_preferences`，嚴禁硬編碼寫死進 Git repo），呼叫 `gemini-3.8-flash`（備援 `gemini-3.5-flash-lite`）生成繁體中文訓練講評與週期課表建議。
  5. **個人設定（Profile）**：Strava 連線狀態、API Key 儲存、LiveTrack 後端網址設定與離線 `activities.csv` 匯入備援。

## 2. 開發守則
- **語言**：所有介面文字、權限說明與 AI 提示詞一律使用**繁體中文**。
- **地圖圖磚**：一律使用 OpenStreetMap（`https://tile.openstreetmap.org/{z}/{x}/{y}.png`）並帶入自訂 `User-Agent`，不使用需計費的 Google Maps SDK。
- **安全性**：程式碼內不得寫死任何 API Key、Strava Cookie 或伺服器密碼。

## 3. 交接後首波開發任務
1. 補齊 `lib/models/activity_record.dart`、`lib/services/strava_service.dart` 與 `lib/features/feed/`（含單趟詳情頁）。
2. 實作 `lib/features/calendar/` 月報表日曆與週記統計。
3. 實作 `lib/services/gemini_service.dart` 與 `lib/features/ai_coach/`。
4. 實作 `lib/services/live_track_service.dart`、`lib/features/live_track/` 與 `lib/features/profile/` 並整合進 `lib/main.dart`。