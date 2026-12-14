# iter-14（2026-12-15）：勝利路徑驗證（win_test）＋結算對稱化＋倒數提示

## 目標（承接 iter-13 待辦）
1. 勝利路徑（殺光怪物＋收光聖物→WON）與死亡路徑的對稱性驗證。
2. 結算面板加「N 秒後返回主選單」倒數視覺提示。

## 完成項目

### 1. 結算對稱化（GameManager）
- 新增 `on_player_won()`：`_check_victory()` 不再直接改 state＋emit，
  改經統一入口——設 `_defeat_timer = DEFEAT_MENU_DELAY` 後才發 `game_won`。
- `_process` 倒數閘門從「只認 LOST」放寬為「LOST 或 WON」：勝利結算同樣
  4 秒自動回主選單（沿用 `defeat_timeout` 訊號，語意＝結算倒數結束）。
  手動點按鈕/R 重開把 state 切離結算態 → 倒數自動取消，與敗北路徑一致。

### 2. HUD 結算倒數提示
- `HUD.tscn` ResultPanel 加 `CountdownLabel`（灰色 14px，面板底部）。
- `_show_result` 兩條路徑都呼叫 `_show_countdown()`；既有 `_process`
  尾段每幀寫「N 秒後返回主選單」（`_menu_countdown` 只在面板可見時遞減，
  純視覺鏡像——真正的換場仍以 GameManager 訊號為準，兩者不同步也不會誤換場）。
- 注意 HUD 已有 `_process`，**倒數逻辑必須併進去，另寫第二個 `_process`
  是 parse error**（同檔同名函式）。

### 3. 新測 win_test（`tests/win_probe.gd`＋`tests/win_test.gd`）
驗證點（全 PASS）：
1. 开局 PLAYING → `take_damage` 清場＋`_collect()` 收聖物（正式死亡/收集路徑）
2. `state == WON(4)`、`monsters_alive == 0`、ResultPanel 可見、文字「勝利」
3. WON **不暫停場景樹**（與 LOST 凍結不同路徑——對稱性檢查）
4. 倒數提示實際顯示「N 秒後返回主選單」
5. R 鍵（`push_input` 正式路徑）重開 → 場景重載、玩家重建、
   state 回 PLAYING、ResultPanel 關閉
- 時序注意：WON 現在也有 4 秒倒數，phase 2 檢查要在倒數到期前完成
  （realtime ≈2.5 秒內做完，測試不加速）。

### 4. ScreenshotMode `--result-shot`
進遊戲 60 幀後一擊致死，等 2 秒截結算面板（`result_defeat.png`）。

## 驗證鏈
- import 0 錯；真跑 death/win probe 全 PASS。
- 回歸：smoke / save / ability / audio / bgm_loop / boss / summon_fx / whoosh
  八測全 PASS（共十測綠）。
- macOS export `build/macos/WarRPG.zip` 83MB、0 error。
- 截圖視覺檢查（視覺模型逐張）：menu 正常；result_defeat 逐字確認
  「你死了」（紅）、「再來一局」「返回主選單」、灰色「2秒後返回主選單」
  倒數提示實際渲染、全繁中無 emoji、無破圖。

## 新雷（必讀）
- **同一腳本檔不能有兩個 `_process`**（parse error：same name as previously
  declared function）。HUD 加週期逻辑要併進既有 `_process`。
- 既有函式區塊之間插代碼時，注意編輯不要把 `if ...:` 與下一行接錯行
  （本輪編輯事故：`if _pause_shot ...:		_pause_shot = false` 同行）。
  改完一定 `--check-only` 過一次。

## 下輪待辦
- 怒吼鏡頭微震＋怒吼聲波特效。（舊，顺延）
- 天空頂部偏灰白，可再加深 sky_top_color。（舊）
- 讀檔後直接處於 WON 邊界的防呆（存檔瞬間怪物清光但聖物未收）。
