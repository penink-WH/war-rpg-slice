# iter-15：BOSS 怒吼三件套——鏡頭微震（trauma）＋貼地雙聲波環（2026-12-15）

## 目標
BOSS 進場怒吼從「只有音效」升級成有衝擊力的演出：鏡頭創傷式微震＋
BOSS 腳邊雙層橙紅聲波環由內向外擴張。

## 新增/修改
- `scripts/core/CameraShake.gd`：全域 trauma 註冊表（static，`add_trauma()`／
  `decay()`），任何系統都能疊加鏡頭震動，CameraRig 統一消費。
- `scripts/world/CameraRig.gd`：每幀讀 CameraShake trauma 疊加微震位移，
  按速率衰減歸零。
- `scripts/fx/RingFx.gd`（autoload）＋ `scripts/fx/RingFxItem.gd` ＋
  `scenes/fx/RingFx.tscn`：`spawn_roar_ring(pos, height)` 生成貼地環，
  雙層（y=0.06 與 0.41 錯開）；環 `PlaneMesh(2,2)`＋自製環帶貼圖，
  `_process` 按 `1-(1-t)²` 擴張 0.6→9 倍、發光按 `(1-t)²` 衰減、播完自毀。
- `assets/textures/fx/roar_ring.png`：PIL 原創 CC0（`tools/gen_roar_ring.py`），
  徑向剖面實心環帶（0.30–0.47r、峰值 alpha 255）。CREDITS_LICENSES.md 已登記。
- 接點：`scripts/ai/MonsterStates.gd` `_play_roar()` 怒吼瞬间
  `CameraShake.add_trauma(0.4)`＋雙環；`MonsterDieState` BOSS 死亡也加震＋環。
- `tests/roar_probe.gd`＋`tests/roar_test.gd`：怒吼觸發後環數=2、
  trauma 峰值≥0.4、衰減歸零、環自毀不洩漏 → `ROARTEST PASS (rings=2 peak_trauma=0.43)`。
- ScreenshotMode `--roar-shot`：鎖怒吼觸發時機（切場景前鎖舊 BOSS
  `_roar_done`、`node_added` 攔截新 BOSS 鎖旗標、等待期每幀釘玩家進激活圈），
  觸發後 3 幀截 `boss_roar.png`。

## 驗證鏈
- roar_probe PASS（rings=2 peak_trauma=0.43）
- 全回歸 12 測 PASS：smoke / save / audio / bgm_loop / ability / death / win /
  boss / summon_fx / whoosh / roar
- macOS export 83MB 0 SCRIPT ERROR
- `--roar-shot` 截圖親眼＋像素掃描（橙紅環帶採樣 1605 點）：橙紅聲波環繞
  BOSS 一圈清楚可見、地形與 BOSS 正常、全繁中無 emoji

## 關鍵雷（必讀）
- **Godot 4.8 StandardMaterial3D 沒有 `DEPTH_TEST_DISABLED`/`DEPTH_TEST_NEVER`/
  `DEPTH_TEST_ALWAYS` 常數**，只有 `no_depth_test` 布爾＋`depth_test`
  （Default/Inverted）。`--check-only --script <單檔>` 可快速驗證常數存在與否。
- **MeshInstance3D 沒有 `render_priority`/`sort_priority`**，渲染順序用
  `VisualInstance3D.sorting_offset`（float）。
- **大面積貼地透明環必須 `TRANSPARENCY_ALPHA_SCISSOR`**：預設排序透明下，
  橫跨大片地形的大平面環對排序極不穩——實測 glow bloom 把全圖染黃、環被
  深度遮蔽到看不見。Scissor（OIT）按像素深度正確合成。
- **環的 HDR 發光能量要壓低（≈1.1）**：世界環境 `glow_enabled=true`，
  emission_energy 5.0 讓 bloom 把整個戰場染黃蓋過地形；5.0→0.45→1.1 掃過
  收斂。環可見度主要靠 albedo 高飽和橙紅（`albedo_color=(1,0.42,0.12)`）。
- **emission 通道不乘 albedo 貼圖的 alpha**：環形只靠 albedo alpha 成形的話
  整個平面等量發光洗屏，emission 必須掛同一張貼圖。
- **不能用 ADD 混合**：大平面加法發光直接把半張圖洗白。
- **4.8 Window/Viewport 沒有 `sort_visible_changed` 訊號、Node 沒有
  `pre_draw` 訊號**（連不上、靜默失敗）。截圖定格的正確做法：環生成後直接
  `set_process(false)` 凍結，再手動釘 `_life`/scale/emission——環的
  `_process` 每幀覆寫外觀，任何 T-pose 撥環在下一个 await 後都白撥。
- **`--roar-shot` 卡死真兇**：連不存在訊號的 ERROR 刷屏＋釘機旗標沒復位
  造成主迴圈每幀硬釘相機。
- 怒吼觸發鏈：玩家出生點距 BOSS 4.2m < 激活圈 10m，BOSS 進場頭 20 幀就
  自然吼完。測試截圖要手動鎖 `_roar_done` 旗標＋每幀釘玩家進激活圈。
- 未入樹節點設 `global_position` 報錯 → `is_inside_tree()` 分流設 position。

## 下輪待辦（iter-16）
- 天空頂部偏灰白，可再加深 sky_top_color。（舊）
- 讀檔後 WON 邊界防呆（存檔瞬間怪物清光但聖物未收）。（舊）
- 環的 noise 擾動/內焰二層（可選打磨）。
