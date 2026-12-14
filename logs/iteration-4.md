# iter-4：暫停選單排版修正＋暫停選單截圖驗證路徑（2026-12-14）

## 目標
清掉 iter-3 遺留待辦：「暫停選單設置入口的截圖驗證」。順帶修掉驗證過程中發現的排版 bug。

## 完成項目
- **ScreenshotMode 新增 `--pause-shot`**：進遊戲 60 幀後開啟暫停選單 → 截 `pause_menu.png` → 退出。
  驗證路徑直調 `PauseMenu._open()`（與 Esc 相同的開關函式）。
- **修復暫停選單按鈕跑版**：`PauseMenu.tscn` 的 Buttons VBox 錨點為 `anchors_preset=4`
  （左邊未錨定，anchor_left=0）。在 1280 宽视口下父 Panel 中心在 640，VBox 的 offset_left=-90
  是相对视口左缘而非 Panel 中心，導致三个按鈕整体偏出 Panel 左边界。
  修法：錨點改 `anchors_preset=5`（anchor_left/right=0.5 水平居中）＋`grow_horizontal=2`，
  並給三個按鈕加 `size_flags_horizontal=4`（容器內水平居中）。
  主選單/設定選單的 Buttons 容器本身已水平錨定居中，無此問題（截圖比對確認）。
- 截圖 `logs/shots-iter4/pause_menu.png` 親眼看圖：暫停面板居中、三按鈕（继续游戏/设置/
  保存并返回主菜单）完整落在面板內、背景為暗化的遊戲場景、HUD 正常、無 emoji、無破版。

## 驗證鏈（全過）
1. `godot --headless --check-only`（ScreenshotMode）乾淨
2. smoke PASS（628 tiles / 89 props / 6 monsters / 3 relics）
3. save_test PASS（怪物 6→4、聖物 3→2、HP 55 還原）
4. macOS export `build/macos/WarRPG.zip` 77MB 成功、日誌無 error
5. 截圖看圖：暫停選單排版正確

## 關鍵雷（必讀）
- `Input.parse_input_event()` 只把事件排進「下一幀」的視窗佇列，且實測不會同步送達
  CanvasLayer 子節點的 `_unhandled_input`——截圖模式下注入 pause 動作事件後立即截圖會截到
  「選單沒開」的畫面。驗證要直調選單的開關函式（同邏輯正牌入口），不要模擬按鍵佇列。
- Godot Control 的 `anchors_preset=4`（垂直居中、左邊錨 0）搭配負的 offset_left 時，
  offset 參考點是「錨點位置」（視口左缘），不是父 Panel 中心——面板內控件要水平居中
  必須 anchor_left=anchor_right=0.5（preset 5/8）並配對 grow_horizontal。

## 下輪待辦
- 主選單遠景地平線黑帶（底板外）→ 遠霧或擴大底板。（舊）
- BGM 循環點改依 sample 精算。（舊）
- 截圖相機繞位會穿進怪物模型（shot_3 近裁剪）→ 半徑加大或高度拉高。
