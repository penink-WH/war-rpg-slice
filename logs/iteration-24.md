# iter-24：BOSS 低血狂暴階段（2026-12-15）

## 目標
BOSS 戰多樣性：跌破 40% HP 進入狂暴——怒吼開戰、旋擊/召喚冷卻 ×0.6、
召喚加存活上限防刷屏、HUD 血條標題變「亡靈將領——狂暴」＋狂暴瞬間外框淡紅。

## 變更
- `scripts/ai/MonsterStates.gd`
  - 新 export：`boss_enrage_frac=0.4`、`summon_interval_min=6.0`、`summon_cap=7`
  - `_check_enrage()`：`_boss_fight` 每幀查（stats 為 null 直接 return，max_hp 從
    resources 取）。跌破閾值一次性錨定 `_enraged`（脫戰回防不解除）：
    冷卻 `boss_attack_cooldown×0.6`（下限 1.6）、`summon_interval×0.6`（下限 6）、
    若未怒吼則立即怒吼三件套（复用 `_play_roar`）
  - `_begin_summon()` 回傳改 bool：`_enraged` 且 `GameManager.monsters_alive ≥ summon_cap`
    時返回 true 不召喚（未狂暴照常召喚——舊 boss/summon 測試零改動）
  - `_field_enemies()` 用 GameManager 帳本（群組計數含屍體與子物理體，iter-21 雷）
- `scripts/core/ScreenshotMode.gd`：新 `--enrage-shot`（疊 --boss-shot）驗收開關
- `scripts/ui/HUD.gd`：`_update_boss_bar()` 讀 `StateMachine/Main._enraged`（duck），
  標題「亡靈將領——狂暴」；狂暴時血條 fill 轉熾紅（第三檔 StyleBox）、
  標題字色每 0.5s 淡紅/金交替（真實毫秒計時，頓幀不歪）
- `scenes/characters/monsters/BoneWarlord.tscn`：補三個新 export 值
- 新測 `tests/enrage_probe.gd`＋`enrage_test.gd`（roar_probe 範式，條件過相）：  1. 等 SpawnSystem `_spawned` 後召喚到帳本滿（7）
  2. 狂暴＋帳本滿 → `_begin_summon` 被擋（pending 恆空）
  3. 清模擬旗標→等一幀（未跌破不提前狂暴）→打到 39%→transition Main→
     補跑 `_check_enrage`：旗標＋冷卻 3.40→2.04／12→7.2＋怒吼環 ≥2（第二環
     0.35s 延遲，用真實毫秒輪詢等）
  4. 再打一下：旗標不丟、環不增（無二次怒吼）

## 驗證鏈
- import 0 錯 → 真跑 `--quit-after 120` 0 SCRIPT ERROR
- **17 測全 PASS**：smoke/save/audio/bgm_loop/ability/death/win/won_boundary/
  boss/summon_fx/whoosh/roar/hitstop/wave/menu_orbit/trail/enrage
- macOS export `build/macos/WarRPGSlice.dmg` 93MB，0 error
- `--shots-dir logs/shots-iter24` 實跑 0 SCRIPT/SHADER ERROR；menu＋三張
  遊戲內截圖視覺檢查（本輪視覺模型 content 常吐空、要靠 reasoning 段，
  shot_3 完整判定全繁中無 emoji 無破圖；shot_1 親眼確認騎士/牆/旗幟/火把
  正常、HUD「擊敗骷髏（剩 6）＋深處動靜（1）」分批生效）
- 新增 `--enrage-shot`（疊在 --boss-shot 上）：BOSS 搬到場心構圖後直接打到
  35%＋補跑 `_check_enrage`。`logs/shots-iter24-enrage/shot_2.png` 親眼確認
  標題「亡靈將領——狂暴」（淡紅）＋血條熾紅約 35%＋玩家與 BOSS 對峙構圖正常
- `.app` 本機直啟 smoke（MISSION §測試與交付）：`build/mac/WarRpgSlice.app`
  重新匯出 0 error → 直接跑二進位 `-- --shots-dir`，完整跑完選單＋3 張遊戲內
  截圖、日誌 0 SCRIPT/SHADER ERROR、正常退出；shot_2 親眼確認遺蹟場景
  （斷柱/城門/旗幟/聖物盾/骷髏）與全繁中 HUD 正常

## 關鍵雷（必讀）
- **`--script` 模式下 `bool(variant)` 構造器解析不到**（HUD 每幀噴
  nonexistent 'bool' constructor）——duck 取旗標一律 `x == true`；且
  `var e := (a and b == true)` 型別推斷失敗，要顯式 `var e: bool = ...`
- **函式簽名改回傳型別要全部 return 路徑補齊**，漏一條是 parse error，
  而且 `--quit-after` 真跑只報一次、後續測試全被連坐（MonsterStates 掛了
  boss/summon/enrage 一起掛）——改完先 `--quit-after 120` 數 SCRIPT ERROR
- **測試手動設狀態旗標（模擬狂暴）時，協程相位開頭要重設**，否則「正式
  路徑自己豎旗」的斷言被自己上相位污染的狀態提前滿足／誤判（本輪 eager
  enrage 兩連敗的根因）
- **AI 狀態機 update 只在 Main 狀態跑**：`take_damage` 切 Hit（0.35s）後
  同步驗收要手動 `transition(&"Main")` 再補跑檢查函式，不能等下一物理幀
- 舊測試假設「滿血就能召喚」：上限設計成**僅狂暴後生效**，既守住 BOSS
  常規召喚節奏（每 12s 一輪）又讓狂暴期有刷屏保險
