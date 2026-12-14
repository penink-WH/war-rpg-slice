# iter-13（2026-12-15）：玩家死亡路徑完善（屍體保護＋戰敗自動回選單）＋death_test

## 目標（承接 iter-12 待辦）
檢查並補完玩家死亡路徑：BOSS/怪物不再追殺屍體、結算畫面可不用滑鼠離開、
死亡換場不殘留跨場景節點。

## 完成項目

### 1. 屍體保護（Die 狀態閘門）
- `PlayerDieState.enter`：hurtbox 設 `invincible`，且每幀重設——結算後在途
  投射物／已排程的 melee_sweep 打到屍體也不再扣血、不再觸發 hit 訊號。
- `CharacterBase._physics_process`：Die 狀態下 velocity 歸零＋仍 `move_and_slide`
  保持落地，但繞過 AI 每幀重設；`MonsterAI._physics_process` 加 Die 閘門，
  死亡角色不再跑 AI 決策（追擊／施法全部停止）。
- 結算由遊戲層統一處理（`GameManager.on_player_died` → `game_lost`），
  `PlayerDieState` 移除舊 RESPAWN 分支殘留，`died` 訊號只發一次。

### 2. 戰敗倒數自動回主選單（4 秒）
- `Constants.DEFEAT_MENU_DELAY := 4.0`。
- 計時器放 `GameManager` autoload：`process_mode=ALWAYS`，`_process` 遞減
  `_defeat_timer`；`on_player_died` 設為 4.0，state 脫離 LOST（手動點按鈕）
  即取消，`defeat_timeout` 訊號觸發。
  - 為什麼放 autoload：結算 `HUD._show_result(false)` 會 `get_tree().paused=true`
    凍結戰局（BOSS 停止前進），場景節點全停——計時必須在不受暫停影響的物件上。
- `HUD` 設 `PROCESS_MODE_WHEN_PAUSED` 活著收訊號；`_on_defeat_timeout` → `_on_menu`
  回主選單。結算畫面不用滑鼠也能離開。

### 3. 換場釋放玩家（迴避 4.8 群組改名 bug）
- 實測新雷：`remove_from_group()` 對「群組名等於自身 StringName 屬性值」的節點
  （`faction=&"player"` 的 Player/Hurtbox）會把群組歸屬**改名**而非移除，
  屍體跨場景殘留進主選單背景戰役被怪物攻擊。唯一可靠修法：換場前 `free()`
  玩家節點，群組歸屬隨物件消失。
- 四條換場路徑統一加釋放：`HUD._on_menu`、`HUD._on_retry`、
  `PauseMenu._on_save_and_quit`、`Main` 的 R 鍵重開。

### 4. 新測 death_test（`tests/death_probe.gd` 啟動器＋`tests/death_test.gd` 探測器）
驗證點（全 PASS）：
1. 开局怪物 ≥7 且 BOSS 在場 → `take_damage(9999)` 一擊致死
2. `state == LOST(5)`、場景樹 paused、ResultPanel 可見
3. 屍體 hurtbox 收 `take_hit(10)` 不扣血（hp ≤ 0 不回升）
4. 暫停中 BOSS `global_position` 跨幀不變（凍結＝不再追殺）
5. 倒數結束自動換到 `MainMenu.tscn`、paused 解除
6. `hurtbox_player`/`character`/`player` 群組無舊場景殘留
   （路徑前綴過濾：主選單背景展示用 Player 合法，掛 `/root/MainMenu` 下）

測試架構（新雷決定）：
- **`--script`（SceneTree）模式下 `await get_tree().physics_frame` 永不恢復**
  （即使 paused=false 也一樣）→ 測試邏輯必須在正常場景處理鏈內執行：
  probe 用 `change_scene_to_packed(Main.tscn)` 走正式換場路徑，
  test 是 `process_mode=ALWAYS` 的 Node 掛在 root 下用 `_process` 驅動相位機。
- 時間加速：`Engine.time_scale = 60`（唯一可靠開關；
  `Window.process_delta` 設了讀回來是 null）。放大時機在死亡之後——
  开局 `Main._ready` 的 await 鏈與 0.05~0.1s 級 create_timer 必須正常步進。

## 驗證鏈
- 語法 `--check-only`：新測檔乾淨（既有腳本的 autoload 識別錯誤為 --script 模式已知行為）。
- 真跑：death_probe PASS（`DEATHTEST PASS (auto-menu ok)`）。
- 回歸：smoke / save / ability / audio / bgm_loop / boss / summon_fx / whoosh
  八測全 PASS（boss_hp=190、total=9、summon bursts=2）。
- macOS export `build/macos/WarRPG.zip` 83MB 成功、輸出 0 error。
- 截圖視覺檢查：menu＋三張遊戲內，視覺模型逐張確認——全繁中
  （聖戰遺蹟／任務：擊敗骷髏（剩7）｜亡靈將領仍在場上／左鍵 斬擊…）、
  無 emoji、無全黑／破圖／貼圖遺失／懸空埋地。

## 新雷（必讀）
1. **`--script` 模式 `await physics_frame`/`process_frame` 永不恢復** → 測試節點
   掛進場景樹內跑（`change_scene_to_packed` 正式入場，current_scene 才會被維護）。
2. **`remove_from_group` 群組改名 bug**（faction StringName 同名群組）→ 跨場景
   清理玩家唯一可靠做法是 `free()` 節點本身。
3. **`Window.process_delta` 設值讀回 null** → headless 時間加速只能用
   `Engine.time_scale`，且要避開开局計時鏈。
4. `--script` 手動 `add_child` 的場景不設 current_scene；`$` unique_name 引用失效
   （iter-12 已記，本輪再驗證：probe 改走 change_scene 後才正常）。

## 下輪待辦
- 勝利路徑（殺死 BOSS→WON）的結算倒數與換場清理對稱性驗證（win_test）。
- 結算面板加倒數提示（4 秒後自動回主選單的視覺線索）。
