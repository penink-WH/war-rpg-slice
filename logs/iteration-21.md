# iter-21：怪物分批出場（wave system）＋HUD 剩敵數校正（2026-12-15）

## 目標
本局 7 隻敵人不再生下來就全部站場上：全部從生成起就 register（`monsters_total`
恆 7、勝利判定／存檔語意完全不動），但只有首批 `wave_initial=4` 隻真的進樹開打；
其餘掛進 `WaveQueue` 容器凍結，場上打剩下才逐隻放行——戰鬥有了「一波一波」的
節奏，玩家不會一進場被 7 隻包夾。

## 設計
- **全部先 register**：`GameManager.register_monster()` 對佇列怪照常計 total/alive，
  所以 `_check_victory()`、存檔 roundtrip、結算面板全部零改動兼容。
- **佇列＝pause 容器**：`_spawn_queued()` 建 `Node3D` 容器（`process_mode=ALWAYS`、
  `set_meta("wave_queue", true)`），怪 `process_mode=DISABLED` 掛進去再進樹。
  群組、hurtbox、`_ready` 全部照走——只有「思考」被凍結。
  - ★ 用 DISABLED 不用 PAUSABLE：結算面板就是 `get_tree().pause=True`，
    PAUSABLE 的佇列怪在結算那幾秒會集體醒過來（實測踩坑）。
  - ★ 先 `holder.add_child(mon)` 再進樹：`CharacterBase._ready` 沿父鏈認
    WaveQueue 決定「不入 hostile_monster 群組」；順序反了 `_ready` 那瞬間
    父節點還是 Main，佇列怪就被當成正規敵人生成（實測：場上多 5 隻）。
  - ★ 容器認身分靠 meta 不靠名稱：`holder.name="WaveQueue"` 第二個容器會被
    Godot 自動改名 `@Node3D@xxx`，名稱判據失效（實測踩坑）；一律
    `get_meta("wave_queue")` 或名稱雙判據。
- **放行節流 `_tick_backlog()`**（_process 每幀）：
  - LOST/WON 不放行（結算面板背後不冒怪）。
  - 場上「活著的 MonsterAI 根節點」≤ `wave_threshold=2` 才放行，且
    `wave_refill_frames=180` 幀冷卻。
  - ★ 場上計數要過濾：`hostile_monster` 群組含掛在怪下的子物理體
    （`@CharacterBody3D@*`），數怪必用 `get_script().resource_path
    .ends_with("MonsterAI.gd")`；且 `hp<=0` 的屍體（Die 狀態 2 秒才 free）
    不算場上——否則殺 2 隻的瞬間計數不降，放行時機全錯。
  - ★ 放行順序：先改 `PROCESS_MODE_INHERIT` 再 `remove_child`。順序反了
    怪在摘出那瞬是 ALWAYS 子嗣＝暫停中也醒著（won_boundary 實測踩坑）。

## 修改
- `scripts/systems/SpawnSystem.gd`：`wave_initial/wave_threshold/wave_refill_frames`
  export；`spawn_all()` 按 `k < wave_initial` 分流 `_spawn()`／`_spawn_queued()`；
  `_tick_backlog()`；`_is_monster()` duck 判據（`m is MonsterAI` 在 --script
  headless 恒 false——class_name 全域命名空間載入期未重建，實測佇列怪被
  當非怪 free 掉）；`_in_wave_queue()` meta 判據；`_is_dead()`；
  `_ensure_hostile_group()` 補 hp≤0 閘門（死亡清場排在補發之前會把屍體
  永久留在敵人群組）。
- `scripts/characters/CharacterBase.gd`：`_ready` 沿父鏈認 WaveQueue
  （名稱 or meta）→ 佇列怪不入 `hostile_monster`/`boss_warlord` 群組。
- `scripts/ui/HUD.gd`：任務列「擊敗骷髏（剩 N）」的 N 改成**場上敵數**
  （`monsters_alive − 佇列數`），並改為每幀刷新——放行瞬間沒有訊號，
  純訊號驅動會顯示「剩 7」（實測截圖抓到）。佇列數只認
  `current_scene/SpawnSystem._backlog`，選單背景的 World 實例不算。
- 測試兼容分批（`hostile_monster` 語意從「本局全部」改為「場上敵人」）：
  - `tests/wave_probe.gd`（**新**，第 15 測）：4 phase——首批 4＋佇列 2 凍結
    且不在群組 → 殺 2 隻放行 1（輪詢不等固定幀）→ LOST → 結算中 400 幀
    不放行。
  - `boss_test`：初始場上 5（首批 4＋BOSS）、召喚後場上 7；total 判據不動。
  - `death_test`：場上 ≥5 且 BOSS 在場即可。
  - `win_test`／`won_boundary_test`：清場／湊數都要加算 `_backlog` 佇列怪。
  - `save_test`：改狀態輪詢「場上＋佇列 ≥7 且 total≥7」才開殺（固定幀在
    分批下會抓到半場開殺、存檔寫髒——實測踩坑）；`_queued_count()` 輔助。

## 關鍵雷（必讀）
- **Godot 同名 add_child 自動改名 `@Node3D@777`**：任何用節點名稱判身分的
  邏輯在「第二個同名容器」起就失效，一律 set_meta。
- **`hostile_monster` 群組不只根節點**：數怪要過濾腳本路徑＋hp>0，
  不然放行/結算/HUD 全部計數錯。
- **Die 狀態屍體在樹上掛 2 秒**（queue_free 跨幀）：群組計數天然含屍體，
  「場上存活數」一律自己過濾 hp。
- **測試的「等待」必須狀態輪詢**：分批＋ModelHost 協程讓「本局齊」的落地
  幀不可預測，固定 `_frames == 60` 判定在分批後必掛（save_test 實測靜默
  卡死到被 --quit-after 強殺，連 FAIL 都來不及印）。
- **佇列怪 `process_mode=DISABLED`**：任何「摘出容器」的代碼先改回
  INHERIT 再摘，順序反了結算暫停中怪會醒。

## 驗證鏈（全過）
1. `--import` 0 錯。
2. **15 測全 PASS**：smoke／save（alive 5＋佇列、total 7）／audio／bgm_loop／
   ability／boss（場上 5→召喚後 7）／summon_fx／whoosh／roar_probe／
   death_probe／win_probe／won_boundary_probe／menu_orbit_probe／
   hitstop_probe／**wave_probe（新：field4+queue2 refill->3 lost_field3
   no-refill-in-lost）**。
3. 實跑非 headless `--shots-dir` exit 0、0 SCRIPT/SHADER ERROR；4 張截圖
   視覺模型逐張確認：全繁中無亂碼無 emoji、任務列「剩 6」＝場上 4＋BOSS−
   佇列 2（分批生效的視覺證據）。
4. `--roar-shot` 怒吼截圖 PIL 增強（Brightness 1.7×＋Color 2.0×）後視覺模型
   判定：橙色圓環＋中心亮色光盤清晰、任務列「剩 5」、無破圖。
5. macOS export `build/macos/WarRPGSlice.dmg` 92MB、0 error。

## 清理
- 刪除暫駐 debug 檔 `tests/wave_dbg3~5.gd`；SpawnSystem 內 SPAWNDBG／
  WAVE_RELEASE 診斷碼全部移除。

## 下一步候選
- HUD 資訊打磨（佇列提示：「深處還有敵人…」）、音效混音巡視。
