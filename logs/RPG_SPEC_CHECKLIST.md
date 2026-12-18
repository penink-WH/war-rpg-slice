# RPG 規格達標清單（每輪更新，最後一欄寫證據）

最後更新：2026-12-18 —— v0.2.2 遊戲體驗修復（鏡頭重寫／加減速移動／8 招 VFX 全可見，run_tests 29 PASS）；iter-41 完成 #11 技能 3→8 與 #13 等級/經驗/技能點；目前達標 12／30。
判斷標準：這是一款「能玩 30 分鐘以上的開放世界 RPG（像《原神》的探索感）」，不是一間房打幾隻怪、也不是幾個小方形區塊拼起來。地圖要大（總可走面積 ≥ 250,000 m²）、各生態區要精緻可辨、有探索動機（錨點／寶箱／收集／世界王／任務）。
**達標規則**：把該列「現況」欄最前面加上 `✅`，並在證據欄補上檔案／測試／截圖證據；`run_tests.sh` 必須全 PASS（新系統要新增測試）。

## 核心規格（#1–#25；Android 已作廢不算）

| # | 項目 | 最低標 | 現況 | 證據（檔案／測試／截圖） |
|---|---|---|---|---|
| 1 | 可玩區域 | 4 區（競技場／城門外圍／地下墓穴／祭壇高地）互相連通 | ✅ 達標：4 區＋传送門上線（Main 掛 WorldDirector），切區帳務＋讀檔落區收斂 | resources/regions/*.tres、scripts/world/*；nav_reach_probe＋region_load_test＋save_test＋won_boundary_probe PASS |
| 2 | 單區可行走面積 | ≥ 70m × 70m，總計 ≥ 20,000 m²（開放世界規模另見 #26） | 3 程序化區 72×72（每區 5,184m²）＋競技場 361m²＝15,913m²（未達 20,000） | RegionBuilder SIDE=72；nav_reach_probe 邊界框檢查 |
| 3 | 高程層 | ≥ 3 層（地面／平台／地下）可走 | 骨架：highlands 三層台（0/0.8/1.6m）＋catacomb 中央石台；可走性未驗 | RegionBuilder _build_highlands/_build_catacomb |
| 4 | 地標與可互動物件 | ≥ 60 | 89 props（競技場）＋每程序化區 ≥60（probe 檢查 prop_count） | smoke_test；nav_reach_probe |
| 5 | 導航可達性 | nav_reach_probe 全目標可達 | PASS（連通圖雙向、門口在界內、出生→門口 raycast 無遮擋、傳送門實跑） | tests/nav_reach_probe.gd 列入 run_tests.sh |
| 6 | NPC | ≥ 6，可對話、有動畫 | ✅ 達標：7 NPC（鐵匠/商人/衛兵/村長/學者/孤兒/隱士），Knight/Mage glb＋idle 循環動畫，E／觸控交談；學者解鎖制（NpcRegistry） | resources/npcs/*.tres×7；npc_dialog_test＋quest_test PASS |
| 7 | 對話系統 | 打字機 + ≥2 處選項分支 | ✅ 達標：打字機 34 字/秒＋點擊快進；6 個 NPC 全有 ≥2 選項分支（spec 只要 2 處） | scripts/ui/DialogueSystem.gd；npc_dialog_test（分支導航全鏈）PASS |
| 8 | 任務 | ≥ 7（主線 3 + 支線 4）+ 日誌 + 追蹤 | ✅ 達標：7 任務（主線 guard_watch→blacksmith_culling→warlord_end 章＋支線 4），QuestSystem 生命週期＋前置放行，HUD 進行中任務追蹤，NPC 對話派工/交付，存檔往返 | resources/quests/*.tres×7、scripts/core/QuestSystem.gd；quest_test PASS |
| 9 | 裝備 | ≥ 15 件、3 部位、稀有度、掉落表 | ✅ 達標（iter-39）：15 件 .tres（武器 6／護甲 4／飾品 5）、稀有度 3 級（普通/精良/稀有）、掉落表掛怪物 kind、防御減傷單點、金币随任务入账、存档 snapshot/restore 往返 | resources/items/*.tres×15、scripts/combat/ItemDef.gd、scripts/core/InventorySystem.gd（autoload）、tests/gear_test.gd **26/26 PASS** |
| 10 | 背包 UI | 裝備／卸下／比較／丟棄 | ✅ 達標（iter-40）：Tab 全局開關＋暫停選單「背包」按鈕；左欄 3 部位已裝備、中欄持有清單、右欄詳情＋比較＋裝備/丟棄（二次確認）；對話中互斥不開；Esc/Tab 關閉且暫停歸屬正確 | scripts/ui/InventoryPanel.gd、scripts/ui/PauseMenu.gd、project.godot input `inventory`(Tab)、InventorySystem.discard()；tests/inv_ui_test.gd **27/27 PASS** |
| 11 | 技能 | ≥ 8 主動（含 AOE／buff／位移各 1） | ✅ 達標（iter-41）：8 主動（Slash／Fireball／Dodge＋衝刺斬＝位移／冰霜新星＝AOE／連鎖閃電＝彈跳 AOE／盾牆＝buff／_field_heal 群補）；attack_type 分流 4 狀態（hit／projectile＋dash／cast＋nova／chain／buff／heal）、減速 status 經 Hurtbox→MonsterAI、護盾吸收單點、飄字＋殘影＋ring/line FX；按鍵 1–5＋觸控 | resources/abilities/*.tres×8、scripts/characters/states/PlayerDashState.gd、PlayerBuffState.gd、scripts/fx/FrostNovaFx.gd、LineFx.gd；tests/skill_test.gd **PASS (fails=0)**＋ability_test 8 招閉環 PASS |
| 12 | 敵人種類 | ≥ 6 + 2 BOSS | 3（戰士/法師/骷髏王） | resources/monsters/*.tres、scenes/characters/monsters/ |
| 13 | 成長 | 等級 1–10、EXP、屬性、技能點 | ✅ 達標（iter-41）：ProgressSystem autoload（殲滅＋交付增量入帳）、等級 1–10 曲線全在 Growth.tres、升級補 HP/MP/攻擊乘算＋技能點、花點三維（攻擊/體力/精神）、HUD 顯示 Lv/EXP/點數、存檔 progress 欄往返（含 spent 帳）| scripts/core/ProgressSystem.gd、scripts/world/GrowthDef.gd、resources/progress/Growth.tres；tests/progress_test.gd **PASS (fails=0)** |
| 14 | 經濟 | 金幣、商人 ≥ 8 商品、藥水 | 0 | |
| 15 | UI 畫面 | 主選單／載入／HUD／小地圖／任務／背包／技能／商店／對話／個人／暫停／結算／設定 | 5（主選單/HUD/暫停/結算/設定） | scenes/ui/ |
| 16 | 小地圖 | 玩家／任務／NPC／傳送門／BOSS | 0 | |
| 17 | 存檔 | 世界狀態 + 祭壇自動存檔 | ✅ 達標：region 欄位＋讀檔落區（非 arena 吞局契約）＋邊界局全圖帳同態 | save_test／region_load_test／won_boundary_probe PASS |
| 18 | 多人區網 | 2 人可連、看得到彼此、同步血量 | 0 | |
| 19 | 多人雲端 | 6 碼房間 + 設定文件 + 自動退回 | 0 | |
| — | ~~Android APK~~ | **不做**（使用者 18:40 指示：只做 macOS） | — | — |
| 21 | 測試 | tools/run_tests.sh 全 PASS（含新系統） | ✅ 達標：27 PASS（含 gear／inv_ui） | run_tests.sh |
| 22 | 官網 | 玩法／按鍵／多人誠實標／≥8 截圖／macOS 下載（Android 已作廢） | ✅ 達標：暗色金邊官網、10 張巡拍截圖、按鍵表、多人誠實標、下載僅 macOS DMG/ZIP、已知問題 | site/index.html＋site/img/*.jpg；https://war-rpg-slice.pages.dev |
| 23 | 個人介面 | 玩家名稱／頭像徽章／統計／等級屬性／存檔槽（自動1+手動1）／設定，存 `user://profile.cfg` | 0 | |
| 24 | 世界精緻化 | 4 區視覺可辨（墓穴有頂與火光、高地祭壇、外圍城門營地、競技場觀眾席）、互動設施（寶箱／補血泉／祭壇存檔）、截圖無黑無糊、角色不可全黑或像 2D 紙片 | 未做 | |
| 25 | 場地牆面角度 | 各區周邊牆（含入場門那一面與對面）方向正確、不轉 90° | ✅ 達標（iter-38c）：`_wall_run` rot 改 `atan2(-dir.z, dir.x)`；碰撞盒 `rotation.y` 同步；四區牆＋城門對齊，巡拍截圖目視確認 | tests/wall_align_probe.gd 列入 run_tests.sh **25/25 PASS** |

## 開放世界加碼（#26–#31；2026-12-17 21:55 使用者指示：「像原神那樣，地圖要大所以精緻」）

| # | 項目 | 最低標 | 現況 | 證據（檔案／測試／截圖） |
|---|---|---|---|---|
| 26 | 開放世界規模 | 單一連續大世界或 5+ 大區無縫互通，總可走面積 **≥ 250,000 m²**（例：5 區各 ≥ 160m×160m）；分塊串流/LOD 或距離剔除保持流暢；世界邊界自然（山壁／懸崖／城牆／海岸）走不出去 | 未做 | |
| 27 | 探索機制 | 體力條＋至少 2 種探索動作（衝刺／滑翔／攀爬／游泳任二，含實作與按鍵）；傳送錨點 ≥ 5（靠近解鎖、地圖可傳送）；探索度％；寶箱 ≥ 30、可採集物 ≥ 20、世界王/精英營地 ≥ 3 | 未做 | |
| 28 | 大地圖 UI | M 鍵全螢幕地圖：全區輪廓／道路／地名、玩家位置朝向、傳送錨點（點擊傳送）、任務／BOSS／自訂標記、縮放平移；HUD 小地圖同步（#16） | 未做 | |
| 29 | 生態與精緻化 | ≥ 5 種可辨識生態（草原／森林／岩山高地／墓穴地城／水岸等）各有專屬地形、植被、建築、色調、環境音；晝夜循環＋霧氣；每區聚落／營地／遺跡／地標 ≥ 3；截圖精緻、不空曠、不黑不糊、角色有立體光影 | 未做 | |
| 30 | 內容與任務擴充 | 主線 ≥ 5 章、支線／世界任務 ≥ 10、可互動 NPC ≥ 12、敵人營地 ≥ 5、首領（世界王）≥ 3、隨機事件 ≥ 3 | 未做 | |
| 31 | 開放世界體驗驗收 | 從頭能連續探索 ≥ 30 分鐘；巡拍截圖 ≥ 12 張（含大地圖、探索動作、寶箱、聚落、Boss、各生態）逐張看過；`run_tests.sh` 全 PASS 含所有新系統；headless 0 SCRIPT ERROR | 未做 | |

## 本輪要做（agent 自己填下一個最小增量）

- 先收尾未 commit 的改動（ScreenshotMode.gd 螢幕截圖修補、site/img 10 張）或回報狀態，然後照順序繼續未達標項目。
- 下一輪（iter-42）：做 #12 敵人種類 3→6＋2 BOSS（新 .tres＋場景＋AI 差異化），再依序 #14→#15→#16→#23→#24→#18/#19→#26→#27→#28→#29→#30→#31。
- 開放世界（#26 起）是**主目標**：地圖要大、要精緻，做完核心系統後全力擴世界（規模→探索→地圖→生態→內容→驗收）。
