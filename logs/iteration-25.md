# iteration-25：魔力經濟資料驅動化＋回魔收斂＋DPM 實測探針（2026-12-15）

## 目標
平衡性巡視（狂暴後 DPS 曲線／藥水經濟）。盤點結果：本專案無藥水系統，
真正的資源經濟是「魔力再生 vs 招式消耗」，且回魔數值散落三處
（PlayerController 硬編 4.0、PlayerMoveState 硬編 2.0、MonsterStates 3.0），
違反「resources 是唯一數值來源」。本輪收斂它並用探針把曲線鎖進測試。

## 變更
1. **資料驅動**：`CharacterStats` 新增 `@export mana_regen = 4.0`；
   `Player.tres` 設 4.0；`PlayerController.mana_regen` 從 `@onready` 硬編
   改為 `_enter_hook` 讀 `stats.mana_regen`。
2. **回魔收斂**：全局唯一入口＝PlayerController 每幀 `regen_mana(mana_regen)`；
   `PlayerMoveState` 的「站著回得快」加成從硬編 2.0 改為
   `stats.mana_regen * REGEN_BONUS_FRAC(0.5)`（基礎的加成比例，非絕對值）。
   設計語意：站樁/走位 6/s、戰鬥狀態（Attack/Cast/Hit/Die/Dodge）只有基礎 4/s
   ——鼓勵「拉開距離回藍」的走位節奏。
3. **新測 `tests/econ_probe.gd`（第 18 測）**，三相位：
   - 相位 1 站樁：drain 式每幀花 0.02 壓住飽和閘門，測得 move_regen≈5.8/s
     ＝基礎×1.5（容差 ±40%）。
   - 相位 2 戰鬥窗口：走 0.5s 進 Run 再停步，1.4s 窗口平均回魔 ≤ 基礎×1.2
     （散落回魔即掛）。
   - 相位 3 DPM：連放 4 顆火球（同幀餵飽魔力量火力上限），
     分母＝cast1→cast4 時間戳差（冷卻間隔）。實測 dpm≈8.0/s，
     理論 4×15/(3×2.5)=8.0 正中；淨耗（對基礎 4/s）≈4/s →
     80 藍全火力可撐 ~20s。判據理論值 ±55%。

## 平衡結論（記錄用）
- 火球 15 藍/2.5s 冷卻：全火力 DPM 8.0 vs 站樁回魔 6.0 → 站樁连放淨耗 2/s，
  80 藍撐 ~40s；走位移動淨耗 4/s 撐 20s。爆发有成本、走位回藍有意義。
- 狂暴 BOSS（iter-24）只改冷卻倍率，不觸魔力經濟，無需再調。
- 無藥水系統：HP 經濟靠閃避無敵幀＋受擊頓幀，暫不加藥水（垂直切片範圍內
  任務/重生閉環已完整），列入後續 polish 備選。

## 驗證鏈
- `--import` 0 錯 → `--quit-after 240` 0 SCRIPT ERROR → **18 測全 PASS**
  （17 既有＋econ_probe）→ macOS export 0 error（102MB dmg）→
  實跑 `--shots-dir logs/shots-iter25` exit 0、0 SCRIPT/SHADER ERROR，
  四張截圖親眼確認：繁中無亂碼無 emoji、騎士/骷髏/场景貼圖模型正常、
  血藍條＋任務列「剩 6」＋深處動靜提示正常。

## 關鍵雷（必讀）
- **`regen_mana` 在 mana ≥ max 直接 return（CharacterBase 飽和閘門）——
  滿藍狀態量回魔永远是 0**。測量前必須 drain（每幀 spend 一點）或先把
  mana 拉離上限；速率 =（淨變化＋drain 支出）/時間才與飽和無關。
- **headless 物理 ~125Hz、delta 縮小：delta 計時（regen、cooldown）在
  headless 都變慢**。速率類判據分母一律用「引擎時間」口徑：或物理幀數
  /60（regen 這種按 delta 累加的），或干脆用資料驅動的 cooldown 常數
  推理論間隔（DPM 用 cast1→castN 時間戳差，與幀率徹底無關）。
  物理幀數換 1/60 秒當 regen 分母會低估 ~2 倍（實測 1.2/s vs 6/s）。
- **協程從 `_process` 啟動：絕對不能 `await _run()`**——把呼叫端也協程化
  並 suspended 在 process_frame，而 `_process` 回傳值被引擎丟棄 →
  永遠無人復甦 → 無聲死掉只剩第一段的 print。正確寫法：直接呼叫
  `_run()`（首段同步跑到第一個 await，之後由被 await 的訊號自己復甦）。
- **`await physics_frame` 而非 process_frame**：regen 全挂在
  _physics_process，headless process_frame 跑得比物理快，等錯訊號視窗內
  可能一個物理幀都沒進。
- **同幀同步的扣款（try_cast→spend_mana）不能靠跨幀水位采样**：補藍餵飽
  也是同步的，幀界采样會把「支出+補齊」的淨變化歸零——直接記函式回傳
  成功時的 cost 步長才是真相。
- **`--script` 模式下 autoload 不是全域標識符**（編譯期 Identifier not
  found: GameManager），一律 `root.get_node_or_null("GameManager")`。
- **測試命名慣例**：`*_test.gd` 有 `extends Node`（掛場景樹跑）與
  `extends SceneTree`（--script 直跑）兩種；前者要跑對應的 `*_probe.gd`
  啟動器。跑測試先看檔頭 extends，別誤判「NO-RESULT」。
- **tscn 註解地雷（本輪踩過已復原）**：`[sub_resource]` 區塊內的 `#` 註解行
  會觸發 Godot 3.x 兼容解析器把整行（含繁中）誤判成 remapped parameter，
  每次載入噴一條乱碼 WARNING（非致命、渲染正確）。修法都更糟：註解移到
  檔案第一行 → `Parse Error: Expected '['`（場景直接壞掉，summon_fx 實測
  bursts=0）；移到 `[gd_scene]` 行之後同样被當區塊內容。**結論：tscn 數值
  旁的說明註解將就噴 WARNING，要寫長說明寫在 iteration log / 同名 .gd；
  不要動 .tscn 的結構。**
