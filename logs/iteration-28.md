# iter-28：BOSS 衝鋒技能（charge）＋ slam_probe（2026-12-16）

## 動機
BOSS 只有旋擊＋召喚兩個技能，近戰追不上高機動玩家時沒有「拉開距離的懲罰」手段。
新增衝鋒：玩家在 chase 距離外且冷卻好時，BOSS 鎖向直線前撲，正面小扇形重複判定。

## 變更
- `scenes/characters/monsters/BoneWarlord.tscn`：新增 charge 系列 @export
  （charge_range=6、charge_speed、charge_duration、charge_cooldown=8、
  charge_damage_mult=1.5、boss_charge_anim），resources/tscn 唯一數值來源。
- `scripts/ai/MonsterStates.gd`：
  - `_charge_timer` 開機 3s、只在已激活接戰時 -=delta（脫戰不充電）；
  - `_boss_fight` chase 分支 `dist >= charge_range and _charge_timer <= 0`
    才 `_begin_charge`——近身混戰永不插隊旋擊節奏；
  - `_begin_charge`：鎖向（起衝瞬間方向，之後不拐彎）＋呼嘯 SFX（pitch 1.15）
    ＋鏡頭微震＋`animation_finished` 兜底解鎖；
  - `_update_charge`：每物理幀直線衝刺＋正面 100° 扇形 2.2m、`_CHARGE_HIT_CD`
    節奏重複判定（每個目標每次衝鋒只中一次：`_charge_hit_msec` 去重）；
  - `_end_charge`：急停、`_charge_timer = charge_cooldown`。
- `scripts/core/ScreenshotMode.gd`：`--slam-shot`（首場 Main 直接拍：BOSS 一入樹
  就被釘住怒吼/開招/衝鋒計時，衝鋒由截圖狀態機手動點火）。
- `tools/run_tests.sh`：全套 20 測一次跑完，每項 perl alarm 180s。
- `run_until_1730.sh`：掛機迭代迴圈（每輪 40 分鐘硬殺、17:00 停）。

## 驗證鏈
- import 0 錯 → slam_probe 單測 PASS → **run_tests.sh 20/20 全 PASS**
  （slam_probe＝第 21 個測試檔、矩陣第 20 項）。
- slam_test 五相位：殺小怪空場 → 風筝位自然起衝（正式觸發路徑，不调私有
  函式）→ 撞擊傷害量級＝melee_damage×1.5 → 收尾前進≥duration×speed×0.6
  ＋冷卻武裝 → 鎖定期二次衝鋒被擋。
- 真機 `--slam-shot` 截圖另報。

## 關鍵雷（必讀）
- **`GameManager.clear_world_entities()` 會 queue_free 整個 hostile_monster
  群組——BOSS 也在裡面**。測試想「留 BOSS 清小怪」不能用它（舊版誤用導致
  跨幀引用變 freed、previously freed 每幀噴錯刷爆 log、協程永不結束＝
  進程無聲掛 19 小時）。正解：小怪 `take_damage(99999)` 走正式死亡鏈
  （MonsterDieState 2s 後 queue_free、帳本同步），聖物留場讓
  `_check_victory`（要 monsters_alive≤0 **且** relics 空）永不自判勝利。
- **把怪搬 500m 高空「驅逐」＝自由落體 velocity 爆衝**，碰撞链把 BOSS 一起
  拖到 y=-1300 → 脫戰清場 → 同樣 freed。也不可行。
- **怪留原地 freeze＋collision_layer=0 會擋 chase 路徑**（BOSS 追不到人，
  1500 幀不起衝）。三條路都試過，殺小怪才是正解。
- **headless 物理 ~125Hz vs project.godot 60Hz → 重力放大约 2 倍**：任何
  微小踏空被放大成自由落體（實測 chase 中 y 一路 -75→-1169）。水平化測試
  檯要每幀釘 y＋`velocity.y = 0`。
- **風筝位必須「動態外推」不能固定座標站樁**：`_boss_fight` 只在
  dist > attack_range(2.4) 前進，站進 2.4m 永久站樁永不起衝；固定站位在
  BOSS 前進後會變成「站在身後」，chase 方向反轉。每幀沿 BOSS→玩家方向把
  玩家外推到 charge_range×1.35，dist 恆 > charge_range → chase 分支每幀有效。
- **BOSS 每幀自己跑 update，任何一幀判定脫戰就翻臉巡場漂流**（漂流中永不起
  衝）。測試要每幀重設 `_aroused=true` 維持激戰態。
- **佈位用 spawn 錨點常量（場心淨地）而非 BOSS 當前位置**：BOSS 巡場可能
  站在半高斷牆（半徑 4m）碰撞體上，「BOSS 正前方 7.5m」落在牆裡 → chase
  沿牆滑 700m 永不進 charge_range。
- **run_tests.sh 清單只能列啟動器**：`extends Node` 的 *_test.gd 直接
  --script 噴 "doesn't inherit from SceneTree"，必須跑對應 *_probe.gd。
- **跨幀引用每幀先验 `is_instance_valid`，失效立即 _fail+quit**——對 freed
  物件存取一次就是無限錯誤噴射的開始。
