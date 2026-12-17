# RPG 規格達標清單（每輪更新，最後一欄寫證據）

最後更新：iter-33（12-17 10:00）
判斷標準：這是一款「能玩 30 分鐘以上的 RPG」，不是一間房打幾隻怪。

| # | 項目 | 最低標 | 現況 | 證據（檔案／測試／截圖） |
|---|---|---|---|---|
| 1 | 可玩區域 | 4 區（競技場／城門外圍／地下墓穴／祭壇高地）互相連通 | 0 | |
| 2 | 單區可行走面積 | ≥ 70m × 70m，總計 ≥ 20,000 m² | 1 區約 ?m² | |
| 3 | 高程層 | ≥ 3 層（地面／平台／地下）可走 | ? | |
| 4 | 地標與可互動物件 | ≥ 60 | 89 props（僅競技場） | smoke_test 計數 |
| 5 | 導航可達性 | nav_reach_probe 全目標可達 | 無測試 | |
| 6 | NPC | ≥ 6，可對話、有動畫 | 0 | |
| 7 | 對話系統 | 打字機 + ≥2 處選項分支 | 0 | |
| 8 | 任務 | ≥ 7（主線 3 + 支線 4）+ 日誌 + 追蹤 | 0 | |
| 9 | 裝備 | ≥ 15 件、3 部位、稀有度、掉落表 | 0 | |
| 10 | 背包 UI | 裝備／卸下／比較／丟棄 | 0 | |
| 11 | 技能 | ≥ 8 主動（含 AOE／buff／位移各 1） | 3 | abilities/*.tres |
| 12 | 敵人種類 | ≥ 6 + 2 BOSS | 3（戰士/法師/骷髏王） | scenes/characters/monsters/ |
| 13 | 成長 | 等級 1–10、EXP、屬性、技能點 | 0 | |
| 14 | 經濟 | 金幣、商人 ≥ 8 商品、藥水 | 0 | |
| 15 | UI 畫面 | 主選單／載入／HUD／小地圖／任務／背包／技能／商店／對話／個人／暫停／結算／設定 | 5（主選單/HUD/暫停/結算/設定） | scenes/ui/ |
| 16 | 小地圖 | 玩家／任務／NPC／傳送門／BOSS | 0 | |
| 17 | 存檔 | 世界狀態 + 祭壇自動存檔 | 基本 | save_test PASS |
| 18 | 多人區網 | 2 人可連、看得到彼此、同步血量 | 0 | |
| 19 | 多人雲端 | 6 碼房間 + 設定文件 + 自動退回 | 0 | |
| 20 | Android APK | build/android/WarRPGSlice.apk 可安裝、觸控可玩 | APK 可安裝；TouchControls 已掛（實機觸控待驗） | build/android/WarRPGSlice.apk 74.5MB、apksigner OK、aapt2 badging OK；scripts/ui/TouchControls.gd |
| 21 | 測試 | tools/run_tests.sh 全 PASS（含新系統） | 20 PASS | run_tests.sh |
| 22 | 官網 | 玩法／按鍵／觸控／多人／≥8 截圖／APK 下載 | v0.1.0 版 | |

## 本輪要做（agent 自己填下一個最小增量）
- iter-33 已完成：Android APK 打通（export preset.1、ETC2/ASTC 開啟、
  SDK 補裝 build-tools 36.1.0＋platform 36、debug keystore）＋ TouchControls
  觸控層（左下搖桿注入 move_* 軸值、右側斬擊/火球/翻滾/暫停按鈕、
  空白區拖曳注入 MouseMotion 視角；僅 OS.has_feature("mobile") 顯示）。
- 下一輪（iter-34）：世界骨架——4 區場景（競技場擴建＋城門外圍＋地下墓穴
  ＋祭壇高地）、區間傳送門＋載入轉場、NavigationRegion3D，
  新增 tests/nav_reach_probe.gd（出生點 flood fill 驗證各區出入口可達）。
