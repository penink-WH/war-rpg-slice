# iter-18：選單背景環繞運鏡緩動（2026-12-15）

## 目標
選單背景相機從恆速環繞（`rotate_y(delta * 0.15)` 定機位感死板）改為
有層次的運鏡：入場緩動加速＋半徑慢擺＋高度呼吸，並加 headless 探針測試。

## 完成內容（scripts/ui/Menu.gd）
- **入場緩動**：角速度 = 基準（TAU/42，約 42 秒一圈）× smoothstep(0→4s)。
  選單剛切換過來背景還在組建、且玩家視線還在按鈕上，前 4 秒鏡頭幾乎
  靜止、平滑加速，不再「入場即恆速」。
- **半徑慢擺**：相機 z 在 2.2 ± 0.35 間以 26 秒週期 sin 慢擺——近拍主角
  與拉開看競技場交替。
- **高度呼吸**：y 以慢 sin 微浮 ±6cm。半徑/高度每幀變動，`look_at` 也
  每幀重算（注視點釘在角色胸口 1.1m，鏡頭自然俯仰）。
- 相機命名 `MenuCam`：`get_node_or_null("Camera3D")` 對非獨名物件取節點
  不可靠（探針實測取回 null），命名後由節點名直取。

## 新增測試（tests/menu_orbit_probe.gd）
- headless 探針：Menu 實例化後取 `_pivot.rotation.y`，比較「前 30 幀 vs
  後 165 幀」的每幀平均角速度——後段（接近恆速）必須高於前段（sin² 緩動
  區），外加相機半徑落在 1.5–3.2 帶內。
- 踩坑：判據最初用「總角度差＋絕對下限」，headless 幀率不固定且 200 幀
  跑不滿 4 秒緩動區 → 誤判 FAIL。改「每幀平均速度相對比較」穩定 PASS。

## 驗證鏈
- import 0 錯。
- 13 測全 PASS（12 既有＋menu_orbit_probe：v_late > v_early、r=2.68）。
- 實跑 `--shots-dir`：exit 0、0 SCRIPT/SHADER ERROR，menu.png＋shot_1–3
  全產出。
- menu.png 視覺模型判定：「背景 3D 場景正常、騎士可見、繁中按鈕無亂碼、
  視角有環繞感、無破圖 → PASS」。
- macOS export：`build/macos/WarRPGSlice.dmg`（0 error）。
