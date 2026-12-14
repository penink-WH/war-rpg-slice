# iter-12：sword_whoosh / spell_whoosh 接入播放（2026-12-15）

## 目標
把 iter-11 產生但未接進播放的 `sword_whoosh.wav` / `spell_whoosh.wav` 接入
玩家招式音效，形成雙層挥剑/施法聲，並補自動測試。

## 完成項目
- `Sfx.play_at()` 新增 `delay_sec` 參數（`AudioStreamPlayer.play(delay)`），
  讓延伸音效可延後到動作中段播放，不阻塞、不新增節點類型。
- `PlayerAttackState._sweep()`：揮劍時 `sword_swing`（低頻）＋延後
  `hit_delay*0.6` 秒的 `sword_whoosh`（高頻風聲，-8dB、pitch 0.75）疊層。
- `PlayerCastState._spawn()`：`fireball_cast` 之後疊延後 `spell_whoosh`
  （-6dB、pitch 0.9、延後 `hit_delay*0.5`），出手瞬間有風聲。
- 新增 `tests/whoosh_test.gd`：
  - 直接以新簽名呼叫 `Sfx.play_at(..., delay>0)`，兩個幀後清點 root 下
    仍存活的 `AudioStreamPlayer3D`（delay 播放中 `is_playing()` 仍為 true，
    頭幀用 `get_playback_position()>0` 兜底）。
  - 玩家 `try_cast(slash/fireball)` 後狀態機必須進 Attack/Cast——
    若 `play_at` 簽名錯這一路徑會直接 SCRIPT ERROR。
  - **WHOOSHTEST PASS**。

## 驗證鏈
- `--import` 0 錯 → 真跑 `--quit-after 300` 無 SCRIPT ERROR。
- whoosh / ability 測 PASS；smoke、save、audio、bgm_loop、boss、summon_fx
  六測全 PASS（boss total=9、summon bursts=2）。
- macOS export `build/macos/WarRPG.zip` 82MB 成功。
- 截圖四張（menu/shot_1..3）視覺模型逐張檢查：全繁中、無 emoji、
  無全黑/破圖/貼圖遺失；「盾牌浮空」為 iter-6 已知的視覺模型誤報
  （騎士左手持盾的正常造型）。

## 關鍵雷（必讀）
- **`AudioStreamPlayer3D` 沒有 `is_finished()`**（只有 `finished` 訊號與
  `is_playing()`）；`play(delay)` 延後期間 `is_playing()==true` 但
  `get_playback_position()==0`，頭幀判定存活要兩者取或。
- **`class_name Sfx`（全 static）不能用 `Sfx.has_method()`**——parse error
  "Cannot call non-static function on the class directly"；測 static 門面
  直接呼叫函式即可，呼叫不存在的方法才會在執行期報錯。

## 下輪待辦
- 怒吼鏡頭微震＋怒吼聲波特效。
- 玩家死亡路徑的 BOSS 行為檢查。
- 天空頂部偏灰白，可再加深 sky_top_color。（舊）
