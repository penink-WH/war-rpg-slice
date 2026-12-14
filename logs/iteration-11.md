# iter-11：BOSS 召喚體落地特效＋破土出場動畫（2026-12-15）

## 目標
BOSS 召喚的骷髏從「凭空出現」改為「法陣亮起＋塵爆＋破土爬出」，完成 iter-10 預留的
`Spawn_Ground_Skeletons` 動畫接入，並補 `--summon-shot` 驗收截圖模式。

## 完成項目

### 1. 落地特效 SummonBurst（scenes/fx/SummonBurst.tscn）
- **紫色魔法陣貼花**：`assets/textures/fx/summon_rune.png`（PIL 自製 CC0，重繪過加粗圓環＋
  刻度＋內接三角形），QuadMesh `orientation=1`（水準朝上）＋identity transform，
  StandardMaterial3D unshaded＋emission（0.7,0.45,1）energy 3.0、`render_priority=10`。
- **塵爆粒子**：GPUParticles3D one_shot，`assets/textures/fx/dust_smoke.png` 煙團貼圖，
  向上擴散＋負重力回落。
- 外掛 `scripts/fx/OneShotFx.gd`：particle `finished` 訊號＋2 秒兜底計時器雙保險 `queue_free`
  （headless 下 finished 不觸發，靠計時器）。

### 2. MonsterStates.gd 接線
- `_release_summons()`：召喚落地當幀，在每個召喚點 `e["pos"] + Vector3(0, 0.12, 0)`
  生成 SummonBurst（先進樹再設 global_position，iter-10 Sfx 同款雷）。
- 召喚體改播 `Spawn_Ground_Skeletons` 破土動畫（`_tick_spawn_anims` 在動畫結束後
  無縫交回常規狀態機；`SUMMON_SPAWN_ANIM` 常量）。

### 3. ScreenshotMode `--summon-shot` 驗收模式
- 流程：進遊戲 +60 幀 → queue_free 全部既有小怪（`_begin_summon` 有存活上限 cap，
  場上 9 隻 > cap 直接不召喚）→ 遮擋樹 `visible=false`（queue_free 樹會崩同幀物理同步）
  → BOSS 搬場心面向 -Z、玩家搬到 BOSS 南方 3.2m → 釘機（沿用 boss 構圖機制）
  → `_begin_summon` 強制觸發 → **輪詢 `_summon_pending` 清空當幀**（不能用定點幀數推算，
  實測 _process 幀計數與遊戲 delta 不同步：due 0.8s 落地只走約 18 個 process 幀）
  → 延後 14 幀（塵爆展開＋破土開演）截圖。
- `_snap()` 先 `await physics_frame` 再 `process_frame`：渲染幀排在 process 之後，
  只等 process_frame 拿到的是「上上步」畫面（實測法陣拍不到的根因）。
- 一般 shot 截圖迴圈加 `not _summon_shot` 攔截，避免提前截圖／清場干擾召喚構圖。

### 4. 音效素材先行（本輪只產檔，接入留下一輪）
- `tools/gen_sfx.py` 新增 `whoosh()` 帶通噪聲掃頻產生器 → `sword_whoosh.wav`、
  `spell_whoosh.wav`（CC0 原創，CREDITS 已登記）。尚未有 `.import` 與播放引用。

### 5. CREDITS_LICENSES.md
- 新增「紋理（本專案原創）」節：summon_rune.png、dust_smoke.png。
- 音效列補 sword_whoosh / spell_whoosh。

### 6. tests/summon_fx_test.gd（headless 專項）
- 驗 `_release_summons` 生成 SummonBurst 數量＝召喚數、每個有 Rune 貼花＋Dust 粒子
  （計數靠腳本路徑 ends_with("OneShotFx.gd")，同幀同名節點會被 Godot 自動改名，
  名字字串匹配不可靠）。

## 驗證鏈（全過）
- `--quit-after 300` 真跑：0 SCRIPT ERROR
- `--import`：0 錯（summon_rune.png ctex／uid 正常生成）
- smoke PASS（611/89/7/3）
- save / ability / audio / bgm_loop / boss / **summon_fx（bursts=2）** 六測 PASS
- macOS export 82MB → 解包確認 pck 內含 summon_rune、SummonBurst、dust_smoke、
  spell_whoosh、sword_whoosh
- `--summon-shot` 截圖（logs/shots-iter11-final/）：親眼看圖——沙漠競技場、BOSS 與玩家
  對峙、召喚體破土姿態、紫色法陣貼花與塵爆進鏡；menu.png 全繁中正常

## 關鍵雷（必讀）
- **tscn 內 Transform3D 180° Y 旋轉讓 quad 貼花消失**：QuadMesh 用 `orientation=1` 後
  transform 保持 identity，不要再手動旋轉。
- **貼地半透明貼花必須 `render_priority = 10`**，否則與地面同深度層被遮蓋若隱若現。
- **特效高度勿過度下沉**（0.35m 直接埋進地面），0.12m 為可視下限附近。
- **`_begin_summon` 有存活上限 cap**：場上小怪 ≥ cap 直接 return 不召喚；
  `queue_free()` 的節點 `get_children()` 仍計入存活到幀末 → queue_free 後必須同幀
  `_release_summons` 強制過關。
- **截圖模式內 queue_free 樹 → 同幀物理同步崩潰**，遮擋物改用 `visible=false`。
- **凍結清單 `_frozen_home` 必須在搬移任何節點之前記錄**（iter-10 同款教訓再驗證一次）。
- **`_process` 的 delta／幀計數與遊戲物理時鐘不同步**（實測 0.8s 召喚計時只走 ~18 個
  process 幀）→ 截圖時機要靠「輪詢狀態」（pending 清空）而非定點幀數推算。
- **`_snap()` 要 `await physics_frame` 再 `process_frame`** 才拿到當幀渲染結果。
- headless 下 GPUParticles3D 不渲染、`finished` 訊號不觸發 → OneShotFx 靠 2s 兜底計時器。

## 下輪待辦
- 怒吼鏡頭微震＋怒吼聲波特效。
- 玩家死亡路徑的 BOSS 行為檢查。
- sword_whoosh / spell_whoosh 接入播放（Sfx 註冊＋攻擊揮空觸發）＋補 .import。
- 天空頂部偏灰白，可再加深 sky_top_color。（舊）
