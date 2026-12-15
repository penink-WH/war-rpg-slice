# iter-23：閃避金色殘影拖尾（AfterImageTrails）＋ trail_probe（2026-12-15）

## 目標
視覺審查回饋：翻滚只是「滑過去」，缺速度感與重量感。做經典動作遊戲的
after-image 拖尾——翻滚期間每隔 0.14s 把玩家當前姿勢凍結成金色殼留在原地，
0.32s 內往暗金淡出。

## 做什麼
- **新 autoload `scripts/fx/AfterImageTrails.gd`**（project.godot 註冊）：
  - 殼 = 再實例同一個 Knight.glb `PackedScene`（快取 `_shell_scene`，
    每次 `load()` 實測 366 萬位元組解析 → 生殼幀 400ms+，必須快取），
    骨架姿勢從玩家骨架逐骨拷貝（先拷 pose 再進樹，進樹立刻關
    Skeleton3D 的 process/physics_process——留著每幀蒙皮是大開銷），
    逐網格蓋金色 unshaded 材質（實心 MIX：ALPHA_SCISSOR 在
    gl_compatibility 把殼渲染成撕裂色塊，實測）。
  - `MAX_SHELLS=3`：殼=glb 實例（15 網格＋41 骨），5 殼曾讓翻滚幀 450ms，
    3 殼（≈0.28s 窗口）視覺足夠。
  - 計時用真實秒 `Time.get_ticks_usec()`：`_delta` 在卡頓/換場時不可靠，
    LIFE 0.32s 一幀就能被假 delta 扣光（殼「生了但 0 次被看到」）。
  - 認領玩家：`node_added` 認場景節點名 "Player"（node_added 派發時
    `_ready` 還沒跑，is_in_group 恆 false，不能用群組）＋`_ready` 補
    `_scan.call_deferred()` 掃 "player" 群組兜底——autoload 的 `_ready`
    早於 Main.tscn 進樹，靜態 Player 會漏認（本輪踩坑）。
  - 殼掛「玩家所在頂層場景」而非 `current_scene`：--script 測試模式手動
    add_child 的場景不是 current_scene，掛錯就看不見。
- **`PlayerDodgeState.gd`**：enter → `trails.start()`、exit → `trails.stop()`。
- **`ScreenshotMode.gd` 新增 `--dodge-shot`**：清場＋藏樹＋玩家釘場心朝 +X，
  每 34 幀重放 `machine.transition(&"Dodge")`（正式狀態機路徑，冷卻/魔力
  釘零），側面低角度釘機跟隨玩家 x，第 55 幀（翻滚中段、拖尾最滿）截圖。
- **新測 `tests/trail_probe.gd`**（第 16 測，SceneTree --script 範式）：
  認領→try_cast(dodge)→殼生成且入樹（max≥2）→exit 後 stop→clear 清空。
- **順手修 `tests/wave_probe.gd`**：--script 模式手動 add_child 的場景不會
  成為 `current_scene`，原 `_ss()` 依賴 current_scene 找 SpawnSystem →
  autoload 存在時反而永遠找不到，600 幀閘誤報 "gm/spawnsystem missing"
  （HEAD 即掛，非本輪引入）。改直接用 `_main`。
- **清殘留 debug print**：HUD `QDBG`（iter-22 遺留）、SpawnSystem `REL frame`。

## ★ 本輪最大的雷（卡死 1 小時+）
`_tick_shells` 原寫法：`while not _shells.is_empty()` + 「只有隊首過期才
pop_front，否則處理後回到迴圈頂」。但處理分支沒有推進量——隊首 t<LIFE 時
`continue` 永不執行、`_shells[0]` 永遠不變 → **無限迴圈整個進程無聲卡死**
（headless 下連 print 緩衝都吐不出，所有探針只顯示前一行的「pre」）。
正解：倒序 for 走一遍，死亡殼 `remove_at`+`queue_free`（要補
`is_instance_valid` 防已 free 殼），存活殼刷色後 `break`（每幀只刷一個：
3 殼輪播 3 幀就一圈，0.32s 壽命 >> 3 幀，視覺無差）。
教訓：`while + 條件 pop` 的每一條分支都必須讓集合或索引有進展。

## 除錯過程（為什麼拖这么久）
`--script` headless 下 dodge 後進程卡死。用 20+ 個最小探針二分：
try_cast 本身 0.24ms、Dodge.enter/exit、trails.start/stop、_spawn_shell
單呼叫、_delta_real、_tick_shells 單呼叫全部正常——最後 AR 探針在
`_tick_shells` 迴圈內印證「同一隊首無限重複」才定位。教訓：卡死無輸出時
先給被懷疑函數的**迴圈內部**加 print，比在外面切段更快。

## 驗收鏈
1. import 0 錯。
2. **16 測全 PASS**：trail_probe（max_shells=3）、wave_probe（修復後）、
   smoke/save/ability/audio/bgm_loop/boss/summon_fx/whoosh、
   death_probe/win_probe/won_boundary_probe/roar_probe/hitstop_probe、
   menu_orbit_probe。
3. 實跑 `--dodge-shot --shots-dir logs/shots-iter23` exit 0、0 SCRIPT ERROR：
   視覺模型（DaisyRose-27B 多模態）判定 `dodge_trail.png`：
   「角色左側 3 個金色人形殘影殼排成拖尾，姿勢各異（持盾/翻滾中/伸手），
   無破圖全黑」→ 拖尾如設計生效。
4. 常規 `--shots-dir` 4 張（menu/shot_1..3）exit 0、0 SCRIPT/SHADER ERROR：
   menu 讀字「聖戰遺跡／魔法戰爭 垂直切片／開始新遊戲／設置／離開遊戲／
   v0.1.0」無破版；shot_2 見「擊敗骷髏 剩 6」任務列＋紅帽法師怪×2，
   全繁中無 emoji。
5. macOS export：zip 91MB 0 error → codesign ad-hoc → `hdiutil create`
   → `build/macos/WarRPGSlice.dmg` 98MB、`hdiutil verify` checksum VALID。

## 產出
- 新：`scripts/fx/AfterImageTrails.gd`（＋.uid）、`tests/trail_probe.gd`（＋.uid）、
  `logs/shots-iter23/{dodge_trail,menu,shot_1..3}.png`
- 改：`project.godot`（autoload）、`PlayerDodgeState.gd`、`ScreenshotMode.gd`
  （--dodge-shot）、`tests/wave_probe.gd`（current_scene 誤報修復）、
  `scripts/ui/HUD.gd`＋`scripts/systems/SpawnSystem.gd`（刪殘留 debug print）
