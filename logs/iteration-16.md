# iter-16：選單天空根因修復＋讀檔邊界路徑（WON 邊界防呆）（2026-12-15）

## 目標
1. 選單背景天空與遊戲內不一致（World.tscn 改了天空選單無感）的根因修復。
2. 讀檔邊界情境防呆：存檔瞬間怪全滅＋聖物已收滿（打完沒等結算就退出），
   讀檔重建後場上 0 怪 0 聖物，正常生成路徑不會再觸發任何勝利檢查——
   要靠存檔計數回填＋補跑勝利檢查，讓這種局讀檔後正確顯示結算面板，
   且不被 4 秒倒數踢回選單。

## 完成內容

### 選單天空（根因）
- `Menu.gd _build_backdrop()`：不再手寫重製 Environment，改為
  `world_env.environment.duplicate()` 直接 clone World 的環境——選單背景
  與遊戲內天空／霧永遠一致，World.tscn 改了選單自動跟隨。
- 摘掉 SubViewport 樹內 World 自帶的 WorldEnvironment：同一棵
  SubViewport 樹有兩個 WorldEnvironment 時「最後進樹的」生效，實測
  ws 先加完整 World（含自己的 env）、後加 sub_env 仍被 World 的 env
  蓋掉，改 sky_top 選單截圖顏色完全不動。
- `World.tscn`：sky_top_color 加深 (0.35,0.42,0.55)→(0.22,0.28,0.44)、
  sky_horizon (0.78,0.66,0.52)→(0.55,0.46,0.4)、sky_energy 1.25→1.35、
  fog_light_color 同步——天空頂部偏灰白的舊待辦一併處理。

### 讀檔邊界路徑（Main.gd）
- 邊界判定：`boundary = load_pending and total>0 and killed>=total and
  relics>=RELICS_REQUIRED`。邊界局跳過 `start_game()`（state 留在選單切好的
  BOOT，`_check_victory` 的 PLAYING 閘門不開，殭屍局不會在 spawn 途中誤判），
  但 start_game 裡與生成無關的復位照做。
- 讀檔局生成時序（ SpawnSystem 大改，見下）。回填鏈完成後：
  `_after_spawn` 灌存檔計數（`apply_loaded_progress(total, killed, relics)`）
  → 切 PLAYING 打開閘門 → `check_victory_now()` 補跑檢查 → 判 WON 後
  `cancel_countdown()` 掐倒數。
- `_wire_and_finish`：訊號 connect 之後，邊界局補發一次 `game_won.emit()`
  驅動結算面板（connect 前同步判 WON 時 emit 沒人收聽），並設倒數哨兵
  `_defeat_timer = -1`（GameManager._process 對 timer<0 的語意：WON 態直接
  return 永不補發 defeat_timeout）。實測踩坑：設 0 的話同幀後續 emit／協程
  恢復鏈讓 _process 看到「WON 且 timer<=0」立刻補發，把剛判贏的局踢回選單。
- 補發只在邊界局做（不查 state==WON）：正常局自然勝利時 connect 已掛好，
  emit 自己驅動 UI；查 state 的話「玩家在 _ready 的 await 兩幀內自然打完」
  的殭屍局會補發兩次 game_won，第二次把剛判贏的局踢回選單（結算面板被吞）。

### SaveSystem 根因修復
- `save_game` 改存**累計擊殺數**（`monsters_killed`），不再用
  `total − alive` 推。實測邊界存檔寫出 killed=0（殭屍 total 恆 0），
  讀檔回填全錯。

### SpawnSystem 生成排程定稿（本輪最大雷區，全部實測斂出）
- 正常局：`_ready` 排 `_spawn_pending` 旗標＋0.001s SceneTreeTimer 訊號鏈，
  `_process` 逐幀補跑兜底（帶 2 幀閘門 `_ready_frame = Engine.get_frames_drawn()`
  起算——實測 add_child 場景裡 Timer 與 ready 同幀觸發，補跑必須等
  「pending 已排定且至少過 2 幀」才兜底）。
- 讀檔局（`arm_spawn_when_skipped`，由 Main._enter_tree 點火）：**不排 Timer**，
  生成改由 `_process` 的「`_skip_ready`（Main 協程恢復段 set_skip_counts
  完成）閘門」獨佔驅動，同幀順序「協程恢復先於 _process」實測成立，
  skip 一定趕得上。
- 回填鏈用 `_process` 驅動狀態機（`_backfill_wait`／`_step_backfill`），
  不用協程 await——實測訊號回呼／_ready 協程 await 續跑在 headless
  「拆場景重建」環境下靜默死亡（print 完全不執行、旗標永不點火）。
- `spawn_all` 帶 skip 跳過生成（已死怪／已收聖物不落地）；完成後
  `_backfill_totals` 回填 total/alive 並點火 `_load_settled`＋`settled` 訊號。

### Main.gd 結構
- `_ready`（正常局同步段）→ `_after_spawn`（接線收尾）→ `_wire_and_finish`
  （HUD 接線＋BGM＋哨兵）；讀檔局 `_finish_ready` 輪詢 `_load_settled`
  旗標（guard 600 幀）後匯入同一路徑。
- ★★ 根因級實測（本輪耗時最深）：**`--script` 模式手動 `add_child` 的場景，
  引擎只對「非根節點」觸發 `_ready`——場景根 Main 的 `_ready` 完全不被呼叫**
  （子節點 SpawnSystem 照觸發），但協程 await 恢復段照跑。讀檔閘門必須點火在
  `_enter_tree`（根節點照觸發、且一定早於子節點 _ready 排的生成 Timer）。
  舊註解「父 _ready 先於子 _ready」的觀察全部作廢，實測順序為
  `SpawnSystem._enter_tree → Main._enter_tree → SpawnSystem._ready`。
- `await get_tree().process_frame` 要求 `current_scene` 非 null（手動
  add_child 不挂 current_scene → 協程當場死在 await，實測踩坑）。

### ScreenshotMode headless 防呆
- `_process` 開頭 `OS.has_feature("headless")` → `set_process(false)`：
  截圖模式autoload 會把遊戲換到主選單，與測試腳本的場景控制互搶。
- `_snap`：headless `get_viewport()` 可能 null，null 直接返回——協程在 null
  上崩掉會讓整個測試協程鏈靜默死掉（實測 save_test 卡死到 5 分鐘逾時）。

### Menu.gd（讀檔旗標消費）
- 「繼續遊戲」設 `load_pending` meta → Main._enter_tree（閘門點火）與
  _ready（消費＋remove_meta）兩段讀取；Menu 端不碰生成邏輯。

### 測試
- `tests/save_test.gd` 重構：phase 0 正常局（殺 2 撿 1 → 存檔）→
  `change_scene_to_packed`(空 Transition 場景) 拆舊 Main → phase 1
  `_start_main(true)` 用 `current_scene = _main; root.add_child(_main)`
  重建（不 remove/re-add、不手動 notification）→ phase 2 f=99 驗收
  alive=5／relics=2／hp=55／total=7。連跑 3 輪穩定 PASS。
- 新增 `tests/won_boundary_test.gd`＋`won_boundary_probe.gd`（同 death_test
  範式：probe 用 change_scene_to_packed 正式入場）：邊界存檔 → 選單
  ContinueBtn → 讀檔重建 → 驗 state=WON、結算面板顯示、倒數被掐
  （`_defeat_timer<0` 且 2 秒後不換場）。連跑 3 輪穩定 PASS。

## 關鍵雷（必讀）
1. **`--script` 手動 add_child 的場景根不觸發 `_ready`**（非根節點照觸發），
   但協程 await 恢復段照跑——任何要在「場景根 ready 時點火」的邏輯一律改
   `_enter_tree`。
2. **同一棵 SubViewport 樹兩個 WorldEnvironment，最後進樹的生效**；要讓
   clone 環境生效必須 `queue_free()` 原 World 的 WorldEnvironment。
3. **訊號回呼／_ready 協程的 await 續跑，在 headless 拆重建場景下靜默死亡**
   （無錯誤、print 不執行）——跨幀狀態機一律用 `_process` 輪詢旗標驅動。
4. **倒數計時器哨兵用 -1 不用 0**：0 在同幀競態下會被 `_process` 立刻補發。
5. **`Engine.get_process_frames_drawn()` 不存在**（用 `Engine.get_frames_drawn()`）；
   `get_stack(true)` 非法；`NOTIFICATION_READY` 要寫 `Node.NOTIFICATION_READY`。
6. **JSON.parse 把所有數字解析成 float**：對 Variant-float 直接 `int()` 在
   4.8 headless 會中斷執行，一律 `int(float(...))`。
7. autoload 跨腳本寫 var 用 `gm.set("k", v)`（直接指派 Variant 型別報錯）。

## 驗證鏈（全過）
- 12 測全 PASS：smoke／save／audio／bgm_loop／ability／death_probe／
  win_probe／boss／summon_fx／whoosh／roar_probe／won_boundary_probe，
  其中 save_test 與 won_boundary_probe 另連跑 3 輪穩定。
- macOS export 87MB，0 SCRIPT ERROR。
- 截圖（menu＋shot_1/2/3）視覺模型逐張確認：天空深藍→暖地平漸層、無破面
  黑塊、繁中標題「聖戰遺蹟／魔法戰爭 垂直切片」與按鈕清晰無亂碼、
  HUD 血條／魔力條／任務計數完整。整體判定 PASS。

## 下輪待辦（iter-17）
- 環的 noise 擾動／內焰二層（可選打磨）。
- 選單背景可加環繞運鏡缓動（目前是定機位）。
