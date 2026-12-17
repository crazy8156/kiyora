# 清曆 Kiyora

家人朋友共用的簡約行事曆。台灣顯示「清曆」，其他地區顯示「Kiyora」（日文「清らか」：清澈、純淨）。
Flutter + Supabase，iOS / Android / 網頁共用一份程式碼。V1 先上架台灣，架構預留國際化。

- 規格：Claude Doc「清曆 V1 後端規格」
- 畫面：Claude Design「清曆 V1 簡約畫面」（和紙風）

## 目前做到哪

| 項目 | 狀態 |
| --- | --- |
| Email 登入 / 註冊 | ✅ 開發用，上架前改 Apple / Google 登入 |
| 月曆（週日開頭、台灣假日、今天標示、切換日曆本） | ✅ |
| 當天行程列表、快速新增 | ✅ |
| 重複行程展開、行程詳情 / 編輯、衝突處理 | ⏳ 下一步 |
| 成員、邀請連結、推播 | ⏳ |

## 開發環境

Windows 與 Mac 輪流開發，兩邊都連**同一個雲端 Supabase 專案**（`kiyora`，東京區，ref `jwtdcsebthcojwclmatr`），所以測試資料兩邊共用，不需要 Docker。

### 第一次在 Windows 上跑

需要：Git、Flutter（加進 PATH）、Android Studio（SDK + 模擬器）。

```powershell
git clone https://github.com/crazy8156/kiyora.git
cd kiyora

# 產生平台資料夾（Windows 做 Android 與網頁；iOS 回 Mac 再加），產生後 commit
flutter create --org app.kiyora --platforms android,web .

# 連線設定（publishable key 本來就公開給 App 用，範本已填好）
copy dart_defines.example.json dart_defines.json

flutter pub get
flutter run --dart-define-from-file=dart_defines.json            # Android 模擬器或實機
flutter run -d chrome --dart-define-from-file=dart_defines.json  # 網頁版
```

## 回到 Mac

```bash
git pull
flutter create --org app.kiyora --platforms ios .
cd ios && pod install && cd ..
copy 或 cp dart_defines.example.json dart_defines.json   # 第一次才需要
flutter run --dart-define-from-file=dart_defines.json
```

## 多語系

畫面文字一律放 `lib/l10n/app_zh.arb`，不要寫死在 Dart 裡。`flutter pub get` 或 `flutter run` 時會自動產生 `lib/l10n/app_localizations.dart`。之後加英文、日文只要新增 `app_en.arb`、`app_ja.arb`。

假日用 ISO 國碼區分（`holidays.pack = 'TW'`），之後加其他國家只是多一組資料。

## 資料庫

- `supabase/migrations/20261217000000_base.sql`：原本在 PGlite 測過的 clearday_schema.sql
- `supabase/migrations/20261217000100_v1_additions.sql`：用量上限、ping()、節日包欄位、付費內容表

改 schema 一律新增 migration 檔，不直接在 Studio 改。套用到雲端：

```bash
supabase link --project-ref jwtdcsebthcojwclmatr   # 第一次，會要資料庫密碼
supabase db push
```

本機 Supabase（`supabase start`，需要 Docker）之後要做破壞性測試時再用。

## keep-alive

`.github/workflows/supabase-keepalive.yml` 每 3 天呼叫一次雲端專案的 `ping()`，避免免費方案閒置 7 天被暫停。上雲端後在 repo 的 Secrets 設定 `KIYORA_SUPABASE_URL` 與 `KIYORA_SUPABASE_ANON_KEY` 才會生效。
