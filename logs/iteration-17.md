# iter-17：怒吼環 noise 徑向擾動（next_pass 疊層）＋內焰二層（2026-12-15）

## 目標
iter-15 的怒吼聲波環是完美圓——真實怒吼的衝擊波邊緣應該不規則、有火舌。
本輪給環帶加 noise 徑向擾動（不再是一個規則圓），並在環心加一層「內焰」
核心光盤（生成即亮、快速熄滅，像怒吼從胸口噴出的火光）。

## 完成內容

### noise 擾動（GDShaderLib.gd 新建）
- Godot 4.8 實測**無** `add_geometry_instance_function`、無 public `set_ngl_*`
  API——給 StandardMaterial3D 注入自訂頂點代碼沒有正路。改走
  **next_pass 疊加層**：`GDShaderLib.noise_wobble()` 回傳一份 ShaderMaterial，
  疊在環帶原材质上——頂點著色器做徑向 sin 疊加波位移（角度頻率 5/11/19，
  低頻 3/7/13 的波谷全藏在機位背面的下半弧、截圖看不見，高頻讓可見
  上半弧也有明顯凹凸），fragment 端把 UV 反向推回同樣的擾動量（貼圖
  跟著環變形，不是環動紋不動），再加 wob2 調制亮度。
- 環帶平面細分 128×128（擾動要足夠頂點才平滑；單一透明群、壽命 0.7s，
  成本可接受）。
- 幅度 RING_WOBBLE=0.11、隨擴張衰減（u_wobble_fade=1−0.55·ease_t）。
- **內焰不疊擾動**：火苗要圓潤核心，抖了不像火；next_pass 多畫一遍也
  多一份 glow 能量（世界環境 bloom 已開）。

### 內焰二層（RingFxItem.gd）
- 新貼圖 `assets/textures/fx/roar_core.png`（PIL 原創 CC0：smoothstep
  實心圓盤＋高斯柔邊，已記 CREDITS_LICENSES.md）。
- `_core` 子 MeshInstance3D：生成即亮（CORE_PEAK_ENERGY=1.05，>1.5 會把
  戰場染黃——實測）、按 CORE_LIFE=0.28s 二次衰減熄滅（比環 0.7s 短得多，
  火光是瞬間的）。子節點不進 roar_ring 群組，測試計數不受影響。

### 踩坑記錄（全部實測收斂）
- `source_albedo` hint 在執行期 set shader code 的路上被拒；
  `depth_test_always` 非法（正寫法 `depth_test_disabled`）；
  GLSL ES 3.0 無 `atan2`（用 `atan(y,x)`）。
- shader 模板用 `%SAMPLER%` 佔位＋`.replace()` 注入，避開 GDScript
  `%` 格式運算子與 GLSL 代碼衝突。
- 截圖狀態機踩坑「**有盤無環**」：凍結迴圈原本排在 _roar_finish 深處，
  第二圈外環（延後 0.35s 生成）在前面 await 的幀裡已擴張衝出畫面。
  正解：環凍結（set_process(false)）提到函式頭第一件事。
- 截圖時機從「觸發後 N 幀」改為「**環自身壽命** _life≥0.28s 或 40 幀
  強制」——real-time 截圖模式未鎖步進，幀數對應的環壽命不穩定。
- `_on_roar_spawn` 修正：等待期内 BOSS 自然怒吼續杯時換新環、清舊引用
  （舊邏輯截圖盯著的舊環早已熬死）。
- 凍結後**什麼都不改**直接截：實測手動撥 _life/scale 會讓 next_pass 疊層
  的 u_time（由環 _process 唯一驅動）停在舊相位，擾動和環大小對不上、
  截圖糊。截前 await 兩幀補渲染（環已凍結不會長跑），backbuffer 一定是
  環入樹後的最新幀。
- Main.gd `_wire_and_finish` 防呆：經 _finish_ready 協程鏈到達時換場可能
  已把節點移出樹，get_tree() 回 null → `create_timer on null` SCRIPT
  ERROR（--roar-shot 切換場景實測觸發）。加 is_inside_tree() 閘門。

### 視覺驗證方法（重要心得）
視覺模型對**未增強**的怒吼截圖一律說「地面無環」（橙色環在暗部＋黃沙地
對比弱）——不可信。鐵律：**先 PIL 增強（Brightness 1.6–1.8×＋Color
2.0–2.2×）再判定**。像素掃描找橙色會誤抓 HUD 暖色，同樣不可靠。
本輪增強圖判定：環存在、邊緣不規則波浪狀、中心亮黃光芒、無破圖 → PASS。

## 驗證鏈
- import 0 錯（GDShaderLib／RingFxItem／ScreenshotMode／Main 全乾淨）。
- 12 測全 PASS：smoke／save／audio／bgm_loop／ability／boss／summon_fx／
  whoosh／roar_probe（rings=2 peak_trauma=0.45）／death_probe／win_probe／
  won_boundary_probe。
- `--roar-shot` 實跑 exit 0、無 SCRIPT／SHADER ERROR（create_timer 防呆後）。
- 截圖 `logs/shots-iter17/boss_roar.png`＋增強版 `boss_roar_boost.png`：
  視覺模型判定「橙色發光圓環＋邊緣不規則波浪狀＋中心亮色光盤＋無破圖
  → PASS」。
- macOS export：`build/macos/WarRPGSlice.dmg`（90MB，0 error）。
