# iteration-10：BOSS 觸發式戰鬥＋屏幕頂部血條

## 目標（取自 iter-9 下輪待辦）
1. BOSS 戰前巡場，玩家靠近才激活＋怒吼；召喚時播施法動畫。
2. 屏幕頂部 BOSS 血條。

## 完成項目

### AI（scripts/ai/MonsterStates.gd）
- **觸發式激活**：新增 `_aroused` / `_roar_done`。未激活的 BOSS 只在鎮守點
  小半徑巡場（`boss_patrol_radius = 2.0`）；玩家進入 `boss_activate_range = 10`
  才怒吼開戰（`boss_roar` 音效，一次）。`enter()` 不重置 `_aroused` →
  讀檔回到已激戰的戰場不會重複怒吼。
- **脱戰**：激活圈(10m) > 视野(8m)。玩家持續離開视野 5 秒（`_despawn_timer`）
  → 脱戰回防、重新靜默巡場，召喚計時器重置為 60% 間隔。
- **召喚動畫**：`_begin_summon()`（播 `Spellcast_Summon` 片段＋`boss_summon`
  音效、生成體先暫存佇列）→ 0.8s 後 `_release_summons()` 落地並
  `GameManager.register_monster()`。`on_anim_finished` 同時處理旋擊與召喚
  兩種解鎖；`_atk_timer` 有 3 秒兜底，animation_finished 沒到也不會卡死。
  - 實查 Skeleton_Warrior.glb 內含 `Spellcast_Summon` 與
    `Spawn_Ground_Skeletons` 兩片段，選 `Spellcast_Summon` 作施法召喚。
  - `play_state_named()` 順帶覆寫 Attack 槽 → 呼叫後立即還原
    `anim_override[&"Attack"] = boss_attack_anim`，旋擊片段不受污染。
- **舊測試相容**：`_summon(m)` 保留為同步路徑（begin + release），並回傳
  實際排進佇列的數給 boss_test 對帳。

### 場景（scenes/characters/monsters/BoneWarlord.tscn）
- Main 節點：`sight_range` 10 → 8（讓位給激活圈），新增
  `boss_patrol_radius = 2.0`、`boss_activate_range = 10.0`。

### HUD（scenes/ui/HUD.tscn ＋ scripts/ui/HUD.gd）
- 屏幕頂部居中 `BossBox`（VBox：標籤「亡靈將領」＋ ProgressBar 520×14）。
- `_update_boss_bar()` 每幀跟血；BOSS 死亡自動隱藏；低於 30% 轉暗紅——
  用預製 StyleBoxFlat `add_theme_stylebox_override` 切換，不改共用
  StyleBox（避免污染其他血條）。

### 修復（Sfx.gd）
- `AudioStreamPlayer3D` 未進樹就寫 `global_position` → 每幀噴
  `!is_inside_tree()` ERROR。修法：先 `add_child` 再設位置。

### 截圖模式（scripts/core/ScreenshotMode.gd）— BOSS 構圖重寫
本輪踩雷最多的地方，規則全部寫進程式註解：
- **每幀釘鏡**：CameraRig._physics_process 每幀把相機搬回「玩家後方平視」，
  一次性的 look_at/global_position 會被 await 期間覆蓋 → 用 `_boss_cam`
  在 `_process` 每幀釘死位置＋俯角，並關掉 CameraRig 的程序。
- **側偏軸**：橫向偏移到「連線方向 × UP」；連線向量再 cross UP 拿反會
  變成拉遠距離（高空俯瞰）。
- **俯角窗口很窄**：瞄太低角色懸在灰幕上、瞄太高地平線出畫城牆懸頂。
  最終：距離 5.2＋高 2.6＋視線瞄「玩家頭與 BOSS 胸口」中點偏 BOSS(0.62)。
- **凍結記出生點要在搬移之前**（shift 只套 BOSS，小怪減 shift 會越拉越歪）。
- **對峙點搬進場心**：BOSS 原點貼 arena 邊緣，鏡頭會框到牆外沙漠。
- 骨架面向：`rotation.y = 0` 面向 -Z（實測），BOSS 設 0、玩家在 -Z 側。

## 驗證鏈（全過）
- `--quit-after 300` 真跑：無 script error（ObjectDB 1 resource 為既有噪音，
  git stash 對照確認非本輪引入）。
- SMOKE PASS（611 tiles / 89 props / 7 monsters / 3 relics）
- BOSSTEST PASS（boss_hp=190, total=9——同步 `_summon` 回傳值對帳相容）
- SAVETEST / ABILTEST / AUDIOTEST / BGMTEST 全 PASS
- macOS export → build/mac/WarRpgSlice.app（167M）成功
- `--boss-shot` 截圖 ×3 ＋ menu：視覺模型＋親眼確認——頂部「亡靈將領」
  橘色血條、巨大帶角骷髏 BOSS 正面聳立、玩家背對鏡頭對峙、場景地平線
  完整、全繁體中文無 emoji 無缺字。

## 下輪待辦
- 怒吼時鏡頭微震＋怒吼特效（目前只有音效）。
- BOSS 血條加名字下方小頭像或符文裝飾（KayKit 素材可取）。
- 召喚體落地時地面法陣貼花（目前直接生成，視覺上缺緩衝）。
- 玩家死亡路徑的 BOSS 行為（脱戰走回鎮守點後重新靜默）。
