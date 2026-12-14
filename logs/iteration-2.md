# Iteration 2 — 存檔/讀檔、暫停與主選單、SFX/BGM、設定持久化

日期：2026-12-14 ｜ 驗證鏈：parse 通過 → save_test PASS 通過 → smoke PASS 通過 → macOS export 通過 → 截圖看圖 通過

## 做了什麼

### 存檔／讀檔（SaveSystem）
- `scripts/core/SaveSystem.gd`（static）：JSON 存 `user://save1.json`（路徑統一自 `Constants.SAVE_PATH`），欄位：version / saved_at / relics_collected / monsters_killed / monsters_total / player_hp / player_mana。
- 讀檔策略＝「跳過生成」：選單「繼續遊戲」→ `GameManager.set_meta("load_pending", true)` → `Main._ready` 消費旗標 → `SpawnSystem.set_skip_counts(killed, taken)` 跳過已殺怪物／已拾聖物 → `spawn_all()` 後 `GameManager.apply_loaded_progress` + `player.restore_vitals`。
- 順序要點：`apply_loaded_progress` 必須在 `spawn_all()` **之後**（SpawnSystem 讀檔模式會把 total 歸零重新累加）。
- 聖物群組歸屬：`SpawnSystem` 在進樹前 `add_to_group("relic")`（4.8 運行動詞加群組不穩的雷）；測試模擬拾取要走「先摘群組再報帳」的真實路徑。

### 暫停選單（PauseMenu）
- `scenes/ui/PauseMenu.tscn`＋`scripts/ui/PauseMenu.gd`（CanvasLayer，process_mode=WHEN_PAUSED）：Esc 開關，繼續／存檔並返回主選單。掛在 Main.tscn 的 HUD 下。

### 主選單（MainMenu）
- `scenes/ui/MainMenu.tscn`＋`scripts/ui/Menu.gd`：背景為**真實世界場景**（World.tscn 實例）＋騎士模型，相機環繞，渲染進 SubViewport（ViewportContainer 拉伸），非純色幾何。
- SubViewport 需自備 WorldEnvironment（天空）＋補底層無縫地板（WorldBuilder `_build_ground` 加 PlaneMesh 底板 y=0.02，補地磚縫隙漏天）。
- 開始新遊戲／繼續遊戲（有存檔且旗標明確才亮）／離開。

### 勝負結算按鈕（HUD）
- 結算面板改為 RetryBtn（重開）／MenuBtn（返回主選單）＋ NewRecordLabel（最佳成績）。

### SFX／BGM
- 程序化合成 wav（Python，自製 CC0）：`assets/audio/sfx/`（sword_swing / fireball_cast / hit_impact / monster_die / pickup / dodge）＋ `assets/audio/bgm/battle_field.wav`（循環）。
- `scripts/core/Sfx.gd` 靜態門面：缺檔靜默略過；3D 音效用 AudioStreamPlayer3D。已掛 PlayerAttack/Cast/Dodge、MonsterDie、RelicPickup。BGM 由 Main 進場播放。
- 已補 CREDITS_LICENSES.md 音效區。

### 設定持久化（ConfigStore）
- `scripts/core/ConfigStore.gd`：`user://settings.cfg`（master_volume / mouse_sensitivity / best 紀錄）。Main 進場 `apply_audio()`；PlayerController 讀 mouse_sensitivity；HUD 結算寫 best 紀錄。

## 踩雷與修法（本輪新增）
- **`--script` 模式（SceneTree）下 autoload 不在全域命名空間**：static 函式（SaveSystem）與測試腳本都不能直接寫 `GameManager`，要經 `root.get_node_or_null("GameManager")` 或參數傳入。
- **讀檔旗標改掛 `GameManager` 的 meta**（原本掛 SceneTree/root meta）：`--script` 模式下 `get_tree()` 與 `root` 不是同一物件，跨模式行為不一致，實測旗標丢了。
- `AudioStreamPlayer3D` 4.8 無 `ATTENUATION_MODEL_INVERSE_DISTANCE` 常數可直接字面引用（enum 解析失敗）→ 移除該行用預設衰減。
- SceneTree 腳本內不能用 `get_tree()`（用 `root`）。
- **tscn 手排節點順序**：子節點（Buttons）必須排在父節點（Panel）之後，否則實例化報 "Parent path has vanished"，整個子樹丟失。按鈕節點被手改弄丟過一次→整檔重寫修復。
- ScreenshotMode 不能在 `node_added` 回呼裡於 Main `_ready` 執行**中途** `change_scene`：Main 協程會在移出樹後繼續跑，HUD／相機漏進選單畫面。改成等 ~15 幀後再切。
- 選單低角度鏡頭會暴露地磚縫隙（透出黑色背景）→ WorldBuilder 鋪無縫底板。`render_priority=-1` 會讓底板蓋住道具（踩過），改用 y=0.02 正常深度。
- `Camera3D.is_current_in_world_3d()` 在 4.8 不存在；SubViewport 內相機 `current=true` 即自動為該 viewport 的相機。

## 新增測試
- `tests/save_test.gd`（headless）：殺 2 怪＋拾 1 聖物→存檔→重建 Main（帶旗標）→檢查存活怪 4／聖物 2／HP 55／total 6。**SAVETEST PASS**。

## 驗收結果
- `--quit-after` 執行無腳本錯誤（僅 exit 時 ObjectDB leak 警告，屬 --quit-after 拆樹时序，非崩潰）。
- smoke：584 tiles / 89 props / 6 monsters / 3 relics → PASS。
- macOS export：`build/macos/WarRPG.zip` 76MB DONE。
- 截圖（真實渲染）：menu.png＝主選單（真實場景背景＋騎士＋三按鈕＋標題），shot_1/2/3＝遊戲內騎士、骷髏戰士+法師包夾、火把光暈、HUD 中文正常。無全黑／破圖／貼圖遺失。

## 已知限制
- 主選單背景遠景仍有地磚縫隙（底板 24x24 以外的地平線黑帶）；低角度可見。後續可加遠霧或擴大底板。
- BGM 循環點用 data.size()/2 粗估（mono 16-bit 假設）。
- 讀檔不還原「玩家位置／怪物剩餘血量」，只對帳數量與主角 HP/MP（垂直切片範圍內取捨）。
