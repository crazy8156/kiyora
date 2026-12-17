# 清曆 whiteday

家人朋友共用的簡約行事曆。Flutter + Supabase，iOS / Android / 網頁共用一份程式碼。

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

## 第一次在 Windows 上跑

需要：Git、VS Code + Flutter 擴充套件、Android Studio（SDK + 模擬器）、Docker Desktop（WSL2）、Supabase CLI。

```powershell
# Supabase CLI（用 Scoop 安裝）
scoop bucket add supabase https://github.com/supabase/scoop-bucket.git
scoop install supabase

git clone https://github.com/crazy8156/whiteday.git
cd whiteday

# 產生平台資料夾（Windows 先做 Android 與網頁；iOS 回 Mac 再加）
flutter create --org tw.whiteday --platforms android,web .

# 本機 Supabase：init 只會補上 config.toml，不會動 migrations
supabase init
supabase start          # 第一次會下載映像檔，要等一陣子
supabase db reset       # 套用 supabase/migrations 底下全部 migration

# 連線設定
copy dart_defines.example.json dart_defines.json
# 編輯 dart_defines.json，貼上 supabase start 印出的 anon key

flutter pub get
flutter run --dart-define-from-file=dart_defines.json
```

連線網址：

| 跑在哪裡 | SUPABASE_URL |
| --- | --- |
| Android 模擬器 | `http://10.0.2.2:54321` |
| Chrome（`flutter run -d chrome`） | `http://127.0.0.1:54321` |
| Android 實機（同一個網路） | `http://<電腦的區網 IP>:54321` |

## 回到 Mac

```bash
git pull
flutter create --org tw.whiteday --platforms ios .
cd ios && pod install && cd ..
flutter run --dart-define-from-file=dart_defines.json   # iOS 模擬器用 http://127.0.0.1:54321
```

## 資料庫

- `supabase/migrations/20261217000000_base.sql`：原本在 PGlite 測過的 clearday_schema.sql
- `supabase/migrations/20261217000100_v1_additions.sql`：用量上限、ping()、節日包欄位、付費內容表

改 schema 一律新增 migration 檔，不直接在 Studio 改，這樣 Windows、Mac、雲端三邊才會一致。

## keep-alive

`.github/workflows/supabase-keepalive.yml` 每 3 天呼叫一次雲端專案的 `ping()`，避免免費方案閒置 7 天被暫停。上雲端後在 repo 的 Secrets 設定 `WHITEDAY_SUPABASE_URL` 與 `WHITEDAY_SUPABASE_ANON_KEY` 才會生效。
