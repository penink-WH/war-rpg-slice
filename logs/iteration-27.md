# iteration-27：脫戰回血＋治療飄字（2026-12-16）

## 目標
玩家脫離戰鬥後緩慢回血（RPG 基本節奏：清完一波能自己站起來繼續打，
不必四處找回血點）。治療要「看得見」：綠字「＋N」走 iter-26 飄字軌道。

## 變更
1. **資料層**：`CharacterStats` 新增 `hp_regen`（點/秒，預設 0＝關）；
   `Player.tres` 設 2.0。只有玩家回血，怪不回。
2. **`PlayerController`（回血主邏輯，_physics_process 支線）**：
   - 三道閘全開才回：① 非戰鬥（5m 敵圈掃描 `_any_enemy_near()`，掃
     `hostile_monster` 群組而非 faction）② 受擊冷卻 4s（`last_damage_msec`）
     ③ 本局生成就位（`_spawn_settled()`，防載入期站在怪堆裡回血）。
   - 累積器 `_heal_accum` 湊滿 1 點才扣血出字（飄字不刷屏）；滿血停。
3. **`CharacterBase`**：take_damage 記帳 `last_damage_msec`；DISABLED 節點
   停 physics（防凍結怪誤記帳）。
4. **`SpawnSystem.is_settled()`**：兩條點火路徑——讀檔回填局
   （_backfill_totals 點火 _load_settled）＋正常局兜底
   （`_spawn_started and not _backfill_wait`）。舊設計正常局永不點火
   （當時無人等待），PlayerController 成了等待者後補全。
5. **`FloatingTexts.popup_heal(target, amount)`**：綠字＋前綴「＋」，與
   傷害共用軌道（釘錨/上飄/淡出/疊字同一套）。獨立入口：治療不是負
   傷害，語意、配色、文字都不同，硬擠 popup 會把 lethal/from_player 搞混。
6. **周邊**：`Projectile` 加入 projectile 群組；`AfterImageTrails` 殼只取
   位置＋等縮（不再複製旋轉）。
7. **新測 `tests/heal_probe.gd`（第 20 測）**七相位：速率實測 6.00/6.03
   （2/s×3 倍速時間）／戰鬥中不回／冷卻閘壓制／載入閘壓制／每拍扣量
   正確／綠字前綴「＋」／滿血停。
8. **ScreenshotMode `--heal-shot`**（疊加在 `--ft-shot` 構圖上）：玩家壓
   殘血 12、凍兩怪、每幀釘回血兩本冷卻帳＋把凍怪推出 5m 偵測圈，
   第 240 幀前一刻釘 `_heal_accum=0.99` 讓截圖幀前一拍必出綠字。

## 驗證鏈
- 真跑 `--quit-after 120` 0 SCRIPT ERROR → **20 測全 PASS**（19 既有＋
  heal_probe）→ macOS export 0 error → zip codesign ad-hoc →
  `hdiutil create` → `build/macos/WarRPGSlice.dmg` 99MB checksum VALID。
- 實跑 `--shots-dir logs/shots-iter27` exit 0、0 SCRIPT/SHADER ERROR，
  menu＋shot_1..3 視覺模型逐張確認：全繁中、無亂碼無 emoji、HUD 正常、
  無破圖貼圖遺失。
- `--ft-shot --heal-shot` 截 `heal_text.png`：像素掃描抓到綠色字塊
  （bbox 654-682×352-373，玩家頭頂），放大裁切視覺模型判讀「浮動文字
  +1，綠色黑描邊」✓。

## 關鍵雷（必讀）
- **截圖模式從不跑 headless**：ScreenshotMode 在 headless 下
  `set_process(false)` 停止狀態機但**進程不自退**——`--headless --
  --shots-dir` 會永久掛起（實測掛 30 分鐘 CPU 不降）。實跑截圖一律
  非 headless。
- **截圖目錄必須先 `mkdir -p`**：Godot `ResourceSaver.save_png` 不建立
  父目錄，目錄不存在時整輪截圖無聲失敗（只噴 Can't save PNG，exit 仍 0）。
- **`collision_layer=0` 凍怪只防「打」不防「偵測」**：heal 局首截零綠字，
  根因是凍怪釘在玩家側前 3.2m < 5m 敵圈，`_any_enemy_near` 恆 true＝
  永遠在戰鬥。偵測圈是真規則不能動，把道具構圖改成把怪推出 9.5m。
- **回血累積器「截圖前一刻釘一次」而非逐幀釘**：逐幀釘 0.99 讓每拍都
  湊滿、字流節奏全亂且截圖仍抓不到字；正確做法是截圖分支前一拍釘
  0.99，下一物理拍必出字，`_snap` 補渲染兩幀即截，字生命 0.9s 必覆蓋。
- **heal 局不能摻傷害攻擊**：ft 局的每 12 幀 take_damage 會重置
  `last_damage_msec` 把回血冷卻永遠壓住——`_ft_frames % 12 == 1 and
  not _heal_shot` 隔開。
- **本機 8087 視覺 API 直連要帶 `reasoning_effort: "low"`**：不帶或帶
  `none` 都 500（chat template 只認 low/high/xhigh/ultra；`none` 觸發
  raise_exception）。多圖一次傳可，read_image MCP 工具走同一入口時也
  受此影響。
