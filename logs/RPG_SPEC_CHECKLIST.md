# RPG 規格達標清單（每輪更新，最後一欄寫證據）

最後更新：iter-37（12-17 14:5x）
判斷標準：這是一款「能玩 30 分鐘以上的 RPG」，不是一間房打幾隻怪。

| # | 項目 | 最低標 | 現況 | 證據（檔案／測試／截圖） |
|---|---|---|---|---|
| 1 | 可玩區域 | 4 區（競技場／城門外圍／地下墓穴／祭壇高地）互相連通 | ✅ 達標：4 區＋传送門上線（Main 掛 WorldDirector），切區帳務＋讀檔落區收斂 | resources/regions/*.tres、scripts/world/*；nav_reach_probe＋region_load_test＋save_test＋won_boundary_probe PASS（22/22） |
| 2 | 單區可行走面積 | ≥ 70m × 70m，總計 ≥ 20,000 m² | 3 程序化區 72×72（每區 5,184m²）＋競技場 361m² | RegionBuilder SIDE=72；nav_reach_probe 邊界框檢查 |
| 3 | 高程層 | ≥ 3 層（地面／平台／地下）可走 | 骨架：highlands 三層台（0/0.8/1.6m）＋catacomb 中央石台；可走性未驗 | RegionBuilder _build_highlands/_build_catacomb |
| 4 | 地標與可互動物件 | ≥ 60 | 89 props（競技場）＋每程序化區 ≥60（probe 檢查 prop_count） | smoke_test；nav_reach_probe |
| 5 | 導航可達性 | nav_reach_probe 全目標可達 | PASS（連通圖雙向、門口在界內、出生→門口 raycast 無遮擋、傳送門實跑） | tests/nav_reach_probe.gd 列入 run_tests.sh |
| 6 | NPC | ≥ 6，可對話、有動畫 | ✅ 達標：7 NPC（鐵匠/商人/衛兵/村長/學者/孤兒/隱士），Knight/Mage glb＋idle 循環動畫，E／觸控交談；學者解鎖制（NpcRegistry） | resources/npcs/*.tres×7；npc_dialog_test＋quest_test PASS |
| 7 | 對話系統 | 打字機 + ≥2 處選項分支 | ✅ 達標：打字機 34 字/秒＋點擊快進；6 個 NPC 全有 ≥2 選項分支（spec 只要 2 處） | scripts/ui/DialogueSystem.gd；npc_dialog_test（分支導航全鏈）PASS |
| 8 | 任務 | ≥ 7（主線 3 + 支線 4）+ 日誌 + 追蹤 | ✅ 達標：7 任務（主線 guard_watch→blacksmith_culling→warlord_end 章＋支線 4），QuestSystem 生命週期＋前置放行，HUD 進行中任務追蹤，NPC 對話派工/交付，存檔往返 | resources/quests/*.tres×7、scripts/core/QuestSystem.gd；quest_test PASS（24/24） |
| 9 | 裝備 | ≥ 15 件、3 部位、稀有度、掉落表 | 0 | |
| 10 | 背包 UI | 裝備／卸下／比較／丟棄 | 0 | |
| 11 | 技能 | ≥ 8 主動（含 AOE／buff／位移各 1） | 3 | abilities/*.tres |
| 12 | 敵人種類 | ≥ 6 + 2 BOSS | 3（戰士/法師/骷髏王） | scenes/characters/monsters/ |
| 13 | 成長 | 等級 1–10、EXP、屬性、技能點 | 0 | |
| 14 | 經濟 | 金幣、商人 ≥ 8 商品、藥水 | 0 | |
| 15 | UI 畫面 | 主選單／載入／HUD／小地圖／任務／背包／技能／商店／對話／個人／暫停／結算／設定 | 5（主選單/HUD/暫停/結算/設定） | scenes/ui/ |
| 16 | 小地圖 | 玩家／任務／NPC／傳送門／BOSS | 0 | |
| 17 | 存檔 | 世界狀態 + 祭壇自動存檔 | ✅ 達標：region 欄位＋讀檔落區（非 arena 吞局契約）＋邊界局全圖帳同態 | save_test／region_load_test／won_boundary_probe PASS |
| 18 | 多人區網 | 2 人可連、看得到彼此、同步血量 | 0 | |
| 19 | 多人雲端 | 6 碼房間 + 設定文件 + 自動退回 | 0 | |
| 20 | Android APK | build/android/WarRPGSlice.apk 可安裝、觸控可玩 | APK 可安裝；TouchControls 已掛（實機觸控待驗） | build/android/WarRPGSlice.apk 74.5MB、apksigner OK；scripts/ui/TouchControls.gd |
| 21 | 測試 | tools/run_tests.sh 全 PASS（含新系統） | 24 PASS（含 quest_test 任務全流程） | run_tests.sh |
| 22 | 官網 | 玩法／按鍵／觸控／多人／≥8 截圖／APK 下載 | v0.1.0 版 | |

## 本輪要做（agent 自己填下一個最小增量）
- iter-37 已完成：任務系統——QuestSystem（生命週期＋怪物/收物計數＋
  對話掛鉤＋存檔）、NpcRegistry（學者解鎖制）、7 份 QuestDef、第 7 個
  NPC 村長、HUD 任務追蹤。24/24 PASS。
- 下一輪（iter-38）：成長＋經濟（等級/EXP/升級/金幣/商人買賣）＋
  裝備背包（≥15 件、3 部位、稀有度、掉落表）。
