# iter-19：受擊頓幀（HitStop）＋環繞截圖釘機修正

## 目標
戰鬥手感補強：命中瞬間的「頓幀」（hit stop）——格鬥／動作遊戲的標準
回饋。順帶修掉環繞截圖被 CameraRig 搶鏡的老問題。

## 做什麼
1. **新增 autoload `HitStop`**（`scripts/fx/HitStop.gd`）：
   - `bump(heavy)` 把 `Engine.time_scale` 壓低（普通 0.2×／0.06s，
     重擊 0.15×／0.1s），真實秒計時自動恢復 1.0。
   - 防重入：窗口內再命中只「延長＋加嚴」不疊加；`MIN_GAP_SEC=0.12`
     冷卻避免被圍毆時頓到頭暈。
   - `process_mode=ALWAYS`：慢速／暫停中都每幀活著；發現「暫停中還壓著
     慢動作」立刻還原，絕不把慢動作拖進選單／結算／換場。
2. **接線**：
   - `CharacterBase.take_damage`：怪受擊（玩家砍中怪）或致命一擊 → bump；
     玩家非致命受擊不頓（被圍毆不暈）。
   - `MonsterStates._play_roar`：怒吼 → heavy bump，配 0.45 trauma 震動。
3. **環繞截圖釘機**（`ScreenshotMode`）：截圖窗口內關掉 CameraRig 的
   `_physics_process`，釘機位→補渲染兩幀→寫檔→交還。

## 踩坑（全部實測收斂）
- **`class_name HitStop` 與 autoload 同名 → parse error**
  "Class hides an autoload singleton"。autoload 腳本不要加 class_name。
- **`:=` 推斷 `Time.get_ticks_usec()/1e6` 觸發 Variant 型別錯誤**
  （warning-as-error）→ 全部改顯式 `: float`。
- **引擎對 time_scale 有下限 clamp**：請求 0.2 生效 ≈0.32。所有測試
  判據改用「引擎幀」當鐘，不用真實秒換算。
- **headless 無 vsync**：一幀真實時間可小到 ms 級，純 delta 累加會把
  0.06s 頓幀拖上百幀 → `_process` 每幀至少推 1/60 真實秒（實機零影響）。
- **致命一擊同幀觸發 Die→結算暫停**：`_process` 的冷卻提前 return 會
  讓「暫停中壓著慢動作」的閘失效，結算倒數被拖死（death_test 實測
  timeout）→ 暫停檢查移到函式頭無條件執行。
- **death_test 用 `Engine.time_scale=60` 加速倒數**與頓幀打架：死亡後
  先清 HitStop 的 `_remain/_target_scale` 再設 60。
- **`--script` 手動 add_child 的節點 `_process` 不驅動**（第 N 次踩）：
  hitstop_test 走 death_test 同款 probe 範式（掛進正常場景處理鏈）。
- **take_damage 接線測試的 CharacterBase 必須入樹**：
  `get_node_or_null("/root/HitStop")` 對樹外節點恒 null → 接線測不到。
- **實跑截圖必須非 headless**（檔頭註解早就寫了，本次忘讀白跑兩輪）：
  headless dummy renderer `get_texture().get_image()` 回 null。
- **環繞截圖被 CameraRig 搶鏡**：await 兩幀之間物理訊號先到，rig 把
  相機搬回追擊視角 → shot_2/3 全是貼臉。BOSS 構圖早就有釘機分支，
  環繞分支現在補上同款（關 rig 物理→釘機→截→交還）。

## 驗證
- import 0 錯
- **14 測全 PASS**（13 既有＋新 `hitstop_probe`：bump 壓低→自動恢復、
  冷卻擋連發、重擊取更嚴、暫停自動還原、接線三態）
- 實跑 `--shots-dir`：exit 0、0 SCRIPT/SHADER ERROR；menu.png＋
  shot_1–3 全部為正常環繞構圖（釘機修復後 shot_2/3 不再貼臉）
- macOS export：0 error

## 結果
命中回饋從「只有火花＋音效」升級為「刀刀有頓感」；怒吼有重節拍。
環繞截圖穩定性提升（三張角度終於是三個角度）。
