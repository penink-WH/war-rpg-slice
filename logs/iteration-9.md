# Iteration 9 — BOSS「亡靈將領 BoneWarlord」

## 本輪目標
加一個有存在感的 BOSS：體型大、红光、專屬旋擊動畫、會召喚骷髏兵、專屬音效，HUD 任務提示同步。

## 實作
1. **數值** `resources/monsters/BoneWarlord.tres`：HP 220、attack_damage_mult 1.8、移速微降。
2. **場景** `scenes/characters/monsters/BoneWarlord.tscn`：重用 Skeleton_Warrior.glb（KayKit），
   scale 1.25（≈2.6m，普通骷髏 0.8≈1.7m）、capsule 加大、`is_boss = true`、
   EyeGlowL/R（頭部 y=1.72 紅 OmniLight）＋DreadAura 紅色大范围光暈。kind=2（BOSS）。
3. **狀態機** `MonsterStates.gd`：Kind.BOSS → `_boss_fight()`：
   - 旋擊：`play_state_named(2H_Melee_Attack_Spin)`（2.4s）＋ `schedule_melee_sweep(…, reach 3.0, 360 度)`，
     動畫播完經 `on_anim_finished()` 解鎖冷卻（`_atk_timer` 時間兜底）。
   - 召喚：每 12 秒 `_summon()` 生成 2 隻骷髏兵（`summon_scene` 由 SpawnSystem 用
     `st.set("summon_scene", warrior_scene)` 注入，避免場景互相引用）＋ boss_summon 音效。
4. **CharacterBase**：`anim_override` 字典讓 `play_state` 覆蓋 anim_map 片段；
   `_on_anim_finished` 轉發 `machine.current.on_anim_finished()`；`is_boss` export
   （群組只能進樹前加 → boss_warlord 群組靠 is_boss，不靠 anim_override）。
5. **MonsterAI**：`schedule_melee_sweep` 改多發佇列 `_sweeps: Array`（dict：due/damage/reach/cos_half），
   `_physics_process` 逐幀消耗；`play_state_named()`；`base_melee_damage` export（BOSS 16）。
6. **SpawnSystem**：`boss_scene`／`boss_pos`（北側 y=+4.2，南門玩家出生方向遙遙相對）、
   `_spawn_boss()`；讀檔相容：BOSS 計入 monsters_total（6→7），`set_skip_counts` 上限
   `warriors+mages+1`，`_skip_monsters > warriors+mages` 時跳過 BOSS（視為已擊殺）。
7. **音效**：程序化合成 `boss_summon.wav`（下滑號角＋低鳴 drone＋幽魂哨音 1.6s）、
   `boss_roar.wav`（tanh 失真怒吼＋粗礪噪聲 1.1s）；`MonsterDieState` BOSS 死亡播 roar。
8. **HUD**：BOSS 在場時任務列追加「｜亡靈將領仍在場上」（查 boss_warlord 群組）。
9. **ScreenshotMode**：新增 `--boss-shot`——把玩家＋BOSS 搬到南門前空曠區構圖、
   小怪移除碰撞層＋每幀歸零速度凍在原位（CharacterBody3D 無 freeze，那是 RigidBody 的）。

## 驗證鏈（全過才 commit）
- 真跑 `godot --headless --path . --quit-after 300`：無 SCRIPT ERROR／Parse Error
  （曾抓到 HUD `get_nodes_in_group` 漏 `get_tree().` 前綴 → 修）。
- smoke_test：`monsters=7 PASS`。
- save_test：total=7、alive=5、relics=2、hp=55 PASS（expect 6→7、alive 4→5）。
- ability／audio／bgm_loop tests：PASS。
- **boss_test.gd（新）**：BOSS 在 boss_warlord 群組、HP 220、hostile_monster 6+1=7、
  `_summon()` 後 7+2=9 且 monsters_total 同步 +9、旋擊多發排程＋受擊不崩 → PASS。
- macOS export：arm64+x86_64、81MB；解包驗證 pck 內含 BoneWarlord（x10）＋boss_summon＋boss_roar。
- 截圖 logs/shots-iter9/（`--boss-shot`）＋視覺模型逐張看：
  - 巨大骷髏 BOSS 進鏡、體型對比騎士壓倒性、紅橙色光暈可見
  - HUD「任務：擊敗骷髏（剩7）｜拾取聖物 0/3｜亡靈將領仍在場上」逐字正確
  - menu.png：四字按鈕全繁中、3D 背景（石牆/火把/騎士）正常
  - 無全黑／破圖／貼圖遺失／文字重疊
- emoji 掃描（.gd/.tscn/.tres/.cfg/.md/.txt）：0。

## 踩雷（新）
- **`--script` 模式 class_name 型別轉換失效**：所有新代碼一律 duck-typing／has_method／call，
  不用 `as MonsterAI`（測試裡 `as MonsterAI` 也換掉）。
- **CharacterBody3D 沒有 `freeze`**（RigidBody3D 專屬），停怪要 collision_layer=0＋每幀歸零 velocity。
- **群組「只加不減」＋anim_override 時序**：`_ready` 時 anim_override 還是空 dict，
  靠它判 BOSS 群組永遠 false → 用場景 export `is_boss`。
- HUD 這種 Node（非 Node3D/SceneTree 繼承者）要用 `get_tree().get_nodes_in_group()`，
  直接 `get_nodes_in_group()` 是 parse error。
- Godot macOS 匯出的 pck 檔名是「<專案名>.pck」（在 Resources/ 下），不是 data.pck。

## 下輪待辦（iter-10 候選）
- BOSS 戰前行為：進戰範圍前巡場／玩家靠近 6m 才激活怒吼（boss_roar 目前只在死亡播）。
- 召喚時播 `Spawn_Ground_Skeletons` 動畫片段（內建 3.57s，現在只有音效）。
- 或：死亡落地的塵土特效／BOSS 血條（屏幕頂部 boss HP bar）。
