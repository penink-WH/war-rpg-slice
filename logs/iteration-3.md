# iter-3：設定選單 UI（音量／靈敏度滑條）＋音訊 bus 分離（2026-12-14）

## 本輪增量
關閉 iter-2 待辦「設定選單 UI 目前只有持久化，無調整介面」：
玩家可在主選單與暫停選單開啟「設置」面板，即時調整並持久化
主音量／音效音量／音樂音量／滑鼠靈敏度。

## 新增／修改
- `scripts/core/AudioBuses.gd`（新）：執行期建立 `Sfx`／`Bgm` 兩條 bus 並掛到 `Master`。
  不寫進 project.godot 的 `[audio] buses`——res:// 下的 bus 檔在匯出環境會出問題。
- `scripts/core/Sfx.gd`：加 `set_bus(name)` 靜態方法；音效改走 `Sfx` bus。
- `scripts/core/ConfigStore.gd`：新增 `sfx_volume`／`bgm_volume` 預設值；
  `apply_audio()` 一次套用到三條 bus（dB 換算、0=靜音）；`apply_volume_now(key)` 供滑條即時生效。
- `scenes/ui/SettingsMenu.tscn` ＋ `scripts/ui/SettingsMenu.gd`（新）：
  Modal CanvasLayer（layer 10、PROCESS_MODE_ALWAYS），四支 HSlider
  （%MasterSlider/%SfxSlider/%BgmSlider/%SensSlider），`value_changed` 即存即生效；
  靈敏度即時寫入 `player.mouse_sensitivity`；Esc／點背景／返回鈕皆可關閉。
- 接線：`Menu.gd`（SettingsBtn＋進選單時 `AudioBuses.ensure_buses()`+`apply_audio()`）、
  `PauseMenu.tscn/gd`（加 SettingsBtn、面板加高）、`MainMenu.tscn`（SettingsBtn）、
  `Main.gd`（`_start_bgm` 前先 ensure_buses；新增 `_shutdown_bgm()` 測試收尾用）。
- `tests/audio_test.gd`（新）：bus 建立／send=Master／dB 與靜音／SettingsMenu 實例化＋
  滑條存在＋持久化 roundtrip → **AUDIOTEST PASS**。

## 順手修掉的 bug
- `RelicPickup.gd`：`_collected` 防重入＋`is_inside_tree()` 位置守衛
  （原本父節點被 free 後 `Sfx.play_at` 噴 `!is_inside_tree()` 錯誤）。
- `SpawnSystem.gd`：聖物生成位置保底離玩家 ≥1.5m。玩家出生點隨機漂移，
  貼身聖物會在進樹同幀被碰觸自動撿走，玩家根本看不到——這是 smoke 偶發
  relics=2 的根因。修後連跑 6 次 smoke 全 PASS（relics 恆 3）。

## 踩雷記錄（必讀）
1. **Godot 4.8 `AudioServer.add_bus()` GDScript 綁定只有 `add_bus(at_position)`、回傳 void**。
   AudioBusLayout 載入版是 C++-only（`--dump-extension-api` 查證）。
   正確做法：`add_bus()` 後用 `set_bus_name()`／`set_bus_send()`。
2. **headless `--script` 模式下，WAV 只要被 `play()` 過，退出時必報
   `2 ObjectDB instances leaked`／`1 resources still in use`**。
   最小重現：一個 AudioStreamPlayer，play→stop→stream=null→free 全做也洩漏
   （無真實播放裝置，播放核心不走釋放路徑）。Godot 4.8 已知行為，
   僅污染測試輸出、不影響真機。測試以 PASS/FAIL 字樣為準；
   `Main._shutdown_bgm()` 仍保留（stop＋擰 stream＋移除節點），
   避免重建場景時 `_start_bgm` 因殘留 Bgm 節點 early-return。
3. **自訂 command-line 參數必須放在 `--` 之後**：
   `godot --path . --shots-dir X` 的參數**不會**進 `OS.get_cmdline_user_args()`
   （實測 args=[]，截圖模式整個不啟動、靜默退出）；
   正確：`godot --path . -- --shots-dir X`。
4. `ScreenshotMode` 改 `_enter_tree` 註冊 `node_added`（`_ready` 太慢會錯過首個節點），
   且主選單背景要等 `Menu.backdrop_ready` 訊號（背景 SubViewport 世界就緒）再截，
   否則切場景最初十幾幀是純黑圖。新增 `--settings-shot`：主選單點「設定」按鈕
   （走玩家同一路徑 `btn.emit_signal("pressed")`）截設定面板後結束。
   注意：截圖模式下「截完設定才 change_scene」，若先切 Main 再截會截到遊戲近拍內臟。

## 驗證鏈
- parse：`godot --headless --path . --import` 無錯誤。
- `smoke_test` PASS（連跑 6 次：terrain 617–645 / props 89 / monsters 6 / relics 3）。
- `save_test` PASS（怪物 6→4、聖物 3→2、HP 55、total 6）。
- `audio_test` PASS（bus／dB／滑條／持久化）。
- macOS export：`build/macos/WarRPG.zip` 74MB，無錯誤。
- 截圖看圖（非 headless 真渲染）：
  - `menu.png`：主選單真實場景背景＋騎士，四按鈕（開始新遊戲／繼續遊戲／設置／離開遊戲），
    「繼續遊戲」置灰正確。
  - `menu_settings.png`：**設置面板完整可見**——主音量／音效音量／音樂音量／
    鼠标灵敏度四條滑條位置與設定值一致（0.8／0.8／0.6／0.5），返回鈕在位。
  - `shot_1..3.png`：遊戲內三方位，角色／場景／HUD 正常，火球特效可見。
- 已知渲染觀察（非本輪範圍）：shot_3 相機繞到正面時會穿進骷髏模型內部（近裁剪），
  屬截圖相機擺位問題，記待辦。

## 下輪待辦
- 主選單遠景地平線黑帶（底板外）→ 遠霧或擴大底板。（舊）
- BGM 循環點改依 sample 精算。（舊）
- 截圖相機繞位會穿進怪物模型（shot_3）→ 半徑加大或高度拉高。
- 暫停選單「設置」入口的截圖驗證（本輪只驗了主選單入口）。
