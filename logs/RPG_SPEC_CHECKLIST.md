# RPG 規格達標清單（每輪更新，最後一欄寫證據）

最後更新：iter-40（12-17 深夜）——#10 背包 UI 達標，27/27 PASS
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
| 9 | 裝備 | ≥ 15 件、3 部位、稀有度、掉落表 | ✅ 達標（iter-39）：15 件 .tres（武器 6／護甲 4／飾品 5）、稀有度 3 級（普通/精良/稀有）、掉落表掛怪物 kind（warrior/mage/boss 分池、已持有不再掉、定種子確定性）、防御減傷單點（CharacterBase.take_damage、70% 封頂）、金币随任务入账、存档 snapshot/restore 往返 | resources/items/*.tres×15、scripts/combat/ItemDef.gd、scripts/core/InventorySystem.gd（autoload）、tests/gear_test.gd 列入 run_tests.sh **26/26 PASS**（含装备→攻击/减伤/幂等回基准闭环断言） |
| 10 | 背包 UI | 裝備／卸下／比較／丟棄 | ✅ 達標（iter-40）：Tab 全局開關＋暫停選單「背包」按鈕；左欄 3 部位已裝備（卸下鈕）、中欄持有清單（稀有度配色＋部位首字、禁 emoji）、右欄詳情＋比較（vs 當前部位已穿件、漲綠跌紅）＋裝備/丟棄鈕（丟棄二次確認 4 秒、裝備中拒丟）；資料層 discard 單點（僅未裝備件、數值零影響）；對話中互斥不開；Esc/Tab 關閉且暫停歸屬正確 | scripts/ui/InventoryPanel.gd、scripts/ui/PauseMenu.gd（背包鈕＋Tab 熱鍵＋pause_menu_shown）、project.godot input `inventory`(Tab)、InventorySystem.discard()；tests/inv_ui_test.gd 列入 run_tests.sh **27/27 PASS**（裝備→攻擊/防禦反推、換裝、卸下/裝備按鈕路徑、比較 -27% 字串、丟棄契約、開閉暫停態） |
| 11 | 技能 | ≥ 8 主動（含 AOE／buff／位移各 1） | 3 | abilities/*.tres |
| 12 | 敵人種類 | ≥ 6 + 2 BOSS | 3（戰士/法師/骷髏王） | scenes/characters/monsters/ |
| 13 | 成長 | 等級 1–10、EXP、屬性、技能點 | 0 | |
| 14 | 經濟 | 金幣、商人 ≥ 8 商品、藥水 | 0 | |
| 15 | UI 畫面 | 主選單／載入／HUD／小地圖／任務／背包／技能／商店／對話／個人／暫停／結算／設定 | 5（主選單/HUD/暫停/結算/設定） | scenes/ui/ |
| 16 | 小地圖 | 玩家／任務／NPC／傳送門／BOSS | 0 | |
| 17 | 存檔 | 世界狀態 + 祭壇自動存檔 | ✅ 達標：region 欄位＋讀檔落區（非 arena 吞局契約）＋邊界局全圖帳同態 | save_test／region_load_test／won_boundary_probe PASS |
| 18 | 多人區網 | 2 人可連、看得到彼此、同步血量 | 0 | |
| 19 | 多人雲端 | 6 碼房間 + 設定文件 + 自動退回 | 0 | |
| — | ~~Android APK~~ | **不做**（使用者 18:40 指示：只做 macOS） | — | — |
| 21 | 測試 | tools/run_tests.sh 全 PASS（含新系統） | ✅ 達標：26 PASS（含 gear_test 装备系统全流程） | run_tests.sh |
| 22 | 官網 | 玩法／按鍵／多人誠實標／≥8 截圖／macOS 下載（Android 依 18:40 指示作廢） | ✅ 達標：暗色金邊官網——9 張 run35 巡拍截圖、按鍵表（WASD/Shift/滑鼠/左/E/空白/F/Esc/R，全為實作鍵）、多人區誠實標「尚未實作」＋docs/MULTIPLAYER_SETUP.md 連結、下載區僅 macOS DMG/ZIP、已知問題 | site/index.html＋site/img/*.jpg×9；https://war-rpg-slice.pages.dev |

## 本輪要做（agent 自己填下一個最小增量）
- iter-40 已完成：#10 背包 UI（裝備／卸下／比較／丟棄＋Tab 熱鍵＋暫停歸屬），
  inv_ui_test 列入 27/27 PASS。
- 下一輪（iter-41）：#11 技能（3→8：冰霜新星 AOE／衝刺斬位移／盾牆 buff／
  連鎖閃電／回復）——abilities/*.tres＋快捷鍵 1-4＋ability_test 擴充。
| 23 | 個人介面 | 玩家名稱／頭像徽章／統計／等級屬性／存檔槽（自動1+手動1）／設定，存 `user://profile.cfg` | 0 | |
| 24 | 世界精緻化 | 4 區視覺可辨（墓穴有頂與火光、高地祭壇、外圍城門營地、競技場觀眾席）、互動設施（寶箱／補血泉／祭壇存檔）、截圖無黑無糊 | 未做 | |
| 25 | 場地牆面角度 | 各區周邊牆（含入場門那一面與對面）方向正確、不轉 90° | ✅ 達標（iter-38c）：`_wall_run` rot 改 `atan2(-dir.z, dir.x)`（沿 X→0、沿 Z→∓PI/2），碰撞盒 `rotation.y` 同步；四區牆＋城門對齊，巡拍截圖目視確認 | tests/wall_align_probe.gd（牆盒↔模型同位同角、world 長軸沿牆、城門與牆列同 rot；附 `--inject-bad` 負向自測注入舊 bug 必 FAIL）列入 run_tests.sh **25/25 PASS** |
