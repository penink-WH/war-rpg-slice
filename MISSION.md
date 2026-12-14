# AC922 2天掛機任務書：奇幻中世紀魔法戰爭 3D RPG 垂直切片（Steam-ready）

## 最高指令（不可違反）
- 連續執行 48 小時，不中斷、不等待確認；每輪結束立刻進下一輪。
- 目標：**可直接上架 Steam 的 macOS 高品質可玩垂直切片（demo）**。品質/穩定/可打包/好玩/可持續優先於內容數量。
- **嚴格架構鎖定**：不得改動下方目錄與分層規則；不得把邏輯堆進單檔/單場景；新增功能只能按既有模組落位。違反即回退該改動。

## 硬性資產/畫面規則（零容忍）
- **禁止純幾何元素**（無貼圖的方塊/圓柱/純色幾何當成品）。所有可見物件必須：貼圖 + 多重幾何拼接 + 模型 + 細節 + 紋理（PBR：albedo/normal/roughness/metallic 至少 albedo+normal）。
- 角色/魔物/招式/動作/特效：使用真實模型骨架與動畫（Mixamo 或同等 CC0），貼圖材質+細節+動作+命中/施法/受擊特效（粒子+貼圖）。禁止 T-pose 成品、禁止無動畫滑步。
- 場景：中世紀奇幻戰場，由多個模型拼裝（地形/建築/道具/植被/廢墟），有碰撞、可漫遊。
- UI：全貼圖/字體繪製，**禁止任何 emoji**（程式碼/資源/字串/按鈕文字皆不可）。
- 素材僅限可商用授權（CC0/可再散布）。每個外部資產記錄來源/授權/檔名於 `CREDITS_LICENSES.md`；未記錄=不可用。禁止執行期下載依賴。

## 玩法範圍（垂直切片，必須完整打通）
- 1 張中世紀奇幻戰場（可漫遊，第三人稱或第一人稱擇一並固定）。
- 1 主角 + 2 種魔物（例：骷髏戰士近戰、黑暗法師遠程施法），有巡邏/追擊/攻擊/死亡。
- 3 招式（例：近戰斬擊、魔法火球、閃避/護盾）各有：動畫、冷卻、命中判定、VFX、SFX、數值資源。
- RPG 最小閉環：HP/魔力、受傷/死亡/重生、任務目標（擊敗魔物/取得物品）、拾取、勝利/失敗畫面。
- 可持續性：存檔/讀檔（`user://`）、設定（音量/滑鼠靈敏度）、可重開不壞檔。
- Steam-ready：macOS export preset（.app，arm64+x86_64 universal）、icon、版本號、啟動畫面、崩潰不閃退、README_BUILD.md、store 素材清單（截圖/描述/標籤草稿）。

## 技術與固定架構（不得更改）
- 引擎：Godot 4.8 (GDScript)。專案根目錄：`war-rpg-slice/`
```
war-rpg-slice/
  project.godot
  export_presets.cfg
  README_BUILD.md
  CREDITS_LICENSES.md
  logs/
  build/mac/                     # 匯出產物
  assets/
    models/{characters,monsters,environment,props}
    textures/{characters,monsters,environment,ui,fx}
    audio/{sfx,bgm}
    fonts/
  resources/                     # 資料驅動（唯一數值來源）
    abilities/*.tres
    characters/*.tres
    monsters/*.tres
    items/*.tres
    quests/*.tres
  scenes/
    main/Main.tscn               # 唯一入口
    world/World.tscn
    characters/Player.tscn
    characters/monsters/*.tscn
    ui/HUD.tscn PauseMenu.tscn MainMenu.tscn
    fx/*.tscn
  scripts/
    core/GameManager.gd SaveSystem.gd InputMap.gd Constants.gd
    characters/PlayerController.gd CharacterBase.gd StateMachine.gd
    combat/Ability.gd Hitbox.gd Hurtbox.gd Projectile.gd CombatSystem.gd
    ai/MonsterAI.gd
    ui/HUD.gd Menu.gd
    systems/QuestSystem.gd Inventory.gd SpawnSystem.gd
  tests/smoke_test.gd
```
- 分層規則：場景負責組裝，腳本負責行為，resources 負責數值；訊號向上、呼叫向下；禁止跨層硬耦合。
- 狀態機：角色動作必經 StateMachine（Idle/Move/Attack/Cast/Hit/Die）；禁止用布林旗標散落控制動畫。

## 每輪迭代循環（強制，寫入 logs/iteration-N.md）
1. 讀取 `logs/progress.md` 決定下一個最小可驗證目標（不可跳過壞掉的基礎）。
2. 實作（遵守架構/資產規則）。
3. 驗證：
   - `godot --headless --path . --check-only`（腳本/場景載入）
   - `godot --headless --path . --export-release "macOS" build/mac/WarRpgSlice.app`
   - 跑 smoke（啟動→載入場景→生成角色→施放招式→退出，截圖存 logs/）。
   - 用視覺檢查截圖：是否有貼圖/模型/非純幾何/UI 無 emoji/畫面不破。
4. 通過才 `git add -A && git commit -m "iter-N: <內容>"`；失敗則修復，**同一問題重試<=3 次**，仍失敗就記錄 blocker 並換路線。
5. 更新 `logs/progress.md`（完成/阻塞/下一步/風險）。

## 測試與交付
- 最終必交：可啟動的 `build/mac/WarRpgSlice.app`、完整 repo、`CREDITS_LICENSES.md`、`README_BUILD.md`（含建置/執行/按鍵）、`logs/`（含截圖）、已知問題清單。
- macOS 驗證：headless 匯出必過；本機直接啟動 `.app` smoke + 截圖驗證（不需付費 Apple 憑證/公證；以未簽名可執行 build 交付）。
- 完成定義：啟動不崩潰、可漫遊、3 招可用、2 魔物可戰鬥、任務可完成、存檔可用、無 emoji、無純幾何佔位、素材授權齊全。

## 禁止事項
- emoji、純幾何成品、未授權/來源不明素材、硬編魔術數字散落、破壞目錄結構、刪改本規格、碰憑證/個人資料。
