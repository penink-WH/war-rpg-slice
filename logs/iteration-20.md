# iter-20：受擊與出招音效補全＋結算倒數改真實秒計時

## 目標
1. 補上 iter-19 頓幀之後的「聲音那一半」：玩家受擊、小怪出招、BOSS
   旋擊目前都是無聲的，打擊回饋斷了一環。
2. 修掉 iter-19 引入的隱患：結算倒數用 delta 計時，被致命一擊的頓幀
   （time_scale 0.2×）拖慢，玩家看到「N 秒後返回」卡住不動。

## 做什麼
1. **玩家受擊音效**（`PlayerHitState.enter`）：`sword_hit` 3D 定位、
   -8dB、隨機 pitch 0.9–1.1。Hit 狀態是 melee 與投射物共用的單一入口，
   一條路全覆蓋。
2. **小怪出招呼嘯**（`MonsterStates._chase_melee`）：`sword_whoosh`
   -10dB、pitch 0.85–1.0——比玩家揮劍輕，且出招瞬間就響，玩家能
   「聽聲預判」閃避窗口。
3. **BOSS 旋擊呼嘯**（`MonsterStates` BOSS attack 分支）：同款音效
   -6dB、pitch 0.7–0.8 更低沉，聽聲音就能分辨大範圍旋擊來了。
4. **結算倒數改真實秒**（`GameManager._process` ＋ `HUD` 鏡像）：
   `Time.get_ticks_usec()` 差分計時，`clampf(real, 0, 1)` 防時鐘跳動。
   致命一擊同幀進 LOST/WON 又同幀觸發頓幀——delta 計時必然被拖慢，
   真實秒完全免疫 time_scale 與暫停。

## 踩坑（全部實測收斂）
- **death_test 的 `Engine.time_scale=60` 加速與真實秒計時互相無效**：
  倒數不隨 time_scale 走之後，60× 毫無作用，測試死等 200 引擎幀
  （真實秒僅 1.6 秒）必然 timeout。修法：死亡後把 time_scale 還原
  1.0（連同 HitStop 的 _remain 一起清），讓引擎幀正常速度推進，
  等待閘 200 → 2000 幀（headless 無 vsync ≈ 125 幀/秒 → 4 秒 ≈ 500 幀）。
- **回歸清單檔名記錯**：`whoosh_probe` 不存在，實際是 `whoosh_test`
  （`--script` 載入失敗只印 ERROR 不會 FAIL 字樣，grep PASS|FAIL 會
  漏看——要連 exit code 一起看）。

## 驗證
- import 0 錯
- **14 測全 PASS**（death_probe 在新計時下重跑 PASS）
- 實跑 `--shots-dir`：exit 0、0 SCRIPT/SHADER ERROR；menu＋shot_1–3
  環繞構圖正常（iter-19 釘機修復持續有效）
- 怒吼截圖 `--roar-shot`＋PIL 增強（Brightness 1.7×／Color 2.0×）：
  金橙色怒吼環＋內焰＋BOSS 血條＋繁中 HUD 全部清晰
- macOS export：0 error

## 結果
打擊回饋三件套湊齊：視覺（火花＋頓幀）＋聽覺（受擊／出招音效）。
結算倒數不再被慢動作污染——這是真實秒計時規則的第一個落地點，
後續任何「玩家等待類」計時都照這個範式。
