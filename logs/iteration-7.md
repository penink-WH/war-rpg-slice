# iter-7：UI 語言統一繁體中文（2026-12-15）

## 目標
progress.md 待辦：「HUD 簡體字（任务/击败骷髅）——交付定位為繁中需統一」。
本輪把全部玩家可見字串（.tscn text、HUD.gd 動態字串）統一為繁體中文。

## 改动
- `scripts/ui/HUD.gd`：任务→任務、击败骷髅→擊敗骷髏、拾取圣物→拾取聖物、斩击→斬擊、
  胜利→勝利、新纪录/击杀→新紀錄/擊殺。
- `scenes/ui/HUD.tscn`：任務/左鍵 斬擊/結果/再來一局/返回主選單，操作提示改
  「WASD 移動  Shift 奔跑  空白鍵 翻滾  Esc 暫停」。
- `scenes/ui/PauseMenu.tscn`：暫停/繼續遊戲/設置/儲存並返回主選單。
- `scenes/ui/MainMenu.tscn`：聖戰遺蹟/魔法戰爭 垂直切片/開始新遊戲/繼續遊戲/設置/離開遊戲。
- `scenes/ui/SettingsMenu.tscn`：設置/音樂音量/滑鼠靈敏度。
- 掃描確認：scripts 與 scenes 全部可見字串已無簡體；程式註解維持原樣（非玩家可見）。
  SaveSystem push_warning 等非 UI 字串本就是繁中。

## 驗證鏈
- `godot --headless --quit-after 300` 真跑：無 SCRIPT ERROR / Parse Error。
- smoke PASS（605 tiles / 89 props / 6 monsters / 3 relics）。
- save_test PASS（怪物 6→4、聖物 3→2、HP 55 還原）。
- macOS export 75MB DONE。
- 截圖 `logs/shots-iter7/`（menu/pause_menu/shot_1..3）→ 視覺模型逐字讀取：
  全部為繁體（聖戰遺蹟、開始新遊戲、暫停、儲存並返回主選單、任務：擊敗骷髏（剩 6）｜
  拾取聖物 3/3、左鍵 斬擊、E 火球、WASD 移動…），無簡體殘留、無缺字方框、無破版、無 emoji。

## 關鍵雷
- 無新雷。`--shots-dir` 截圖一次跑 `--pause-shot` 只出 menu+pause；遊戲內 shot 要再跑一次
  不帶 `--pause-shot`（兩次疊在同一目錄即可湊齊 5 張）。
