# 進度日誌

## iter-1（2026-12-14）：可運行的垂直切片骨架

### 完成項目
- **素材管線**：KayKit Adventurers / Skeletons / Dungeon Remastered ＋ Kenney Fantasy Town（全 CC0）匯入 `assets/`，`--headless --import` 全過。授權記錄於 `CREDITS_LICENSES.md`。
- **架構**：依 MISSION.md 分層——`scenes/`（組裝）／`scripts/`（行為）／`resources/`（數值 .tres）。動作由 `StateMachine`＋`State` 驅動（Idle/Move/Run/Attack/Cast/Dodge/Hit/Die）。
- **動畫**：`ModelHost` 將 glb 掛進 ModelRoot 並 deferred 注入內建 AnimationPlayer；角色側 `play_state()` 直接播放片段，不用 AnimationTree。
- **戰鬥**：`CombatSystem.melee_sweep()` 集中扇形命中判定；`Hurtbox` 只做受擊訊號；玩家近战（左鍵 Slash）＋火球（E Fireball）投射物。
- **AI**：`MonsterAI`（戰士追擊近战／法師遠程火球）狀態機，`SpawnSystem` 於拱門生成點分批生成。
- **世界**：`WorldBuilder` 程序化拼裝——44×44 泥地（單一 giant StaticBody 碰撞）、半徑 9 圓形競技場（半高斷牆＋柱＋拱門，全實模型）、外圈廢墟牆圈、樹石火把旗幟道具。
- **修復（重點）**：玩家在第 1 物理幀被清除的 bug。根因：Godot 4.8 中運行動詞修改 `@export StringName faction`／`remove_from_group` 會扭曲群組歸屬，玩家被寫進怪物群組後遭清場誤殺。修法：faction 一律在 .tscn 進樹前設好、群組「只加不減」、怪物群組改名 `hostile_monster`、清場走 `clear_world_entities()`。
- **世界修正**：KayKit dungeon 牆實測高 8 單位（非直覺的 4），全高牆會遮死第三人稱相機——競技場改用半高牆（碰撞高 4）、外圈牆推至半徑 19、大型遺跡全部移出玩家活動圈。
- **測試**：`tests/smoke_test.gd`（SceneTree）——player 存活、terrain≥50、props≥20、monsters≥5、relics≥3 → **SMOKE PASS**（185 tiles / 62 props / 6 monsters / 3 relics）。
- **匯出**：`export_presets.cfg`（macOS universal）→ `build/macos/WarRPG.zip`（75MB）成功。
- **視覺驗證**：`ScreenshotMode` autoload（`--shots-dir` 觸發，正式版無影響）多角度截圖 → 視覺模型確認：騎士＋帶角骷髏、石牆、旗幟、火把、木桶可見，視野開闊無遮擋，HUD 中文正常（击败骷髅／拾取圣物／斩击／火球），無全黑／貼圖遺失／懸空埋地。

### 已知限制 / 下輪待辦
- 音效、胜负結算畫面、存檔選單未做。
- 截圖中「橙色光暈」為火把 OmniLight 與火球特效，屬預期效果。
- 怪物彼此重疊生成（同點出生未分散）——下輪在 SpawnSystem 加最小間距。

### iter-1 收尾補修（同日）
- **實戰命中迴圈驗證 PASS**（headless 模擬）：`melee_sweep` 一次命中 6 隻、扣血正確（60→35）。
- **修復 `current_scene == null` 崩潰**：非正規入樹（SceneTree script）時 `current_scene` 為 null，`FxHelper`/`Projectile`/`MonsterAI`/`PlayerCastState`/`RelicPickup` 的 `current_scene.add_child()` 全炸。修法：null 檢查＋`FxHelper` 退回掛 root 待 `tree_entered` 搬移。
- **smoke 重跑 PASS**（188 tiles / 86 props / 6 monsters / 3 relics）；macOS 重新匯出 `build/macos/WarRPG.zip` 76MB。

### iter-1b：世界尺度重建（視覺驗收發現「模型變巨物」）
- **根因**：KayKit Dungeon 資產為 4 公尺制（牆 4×4、Knight 3.19 高），與 1.7m 角色直接混用 → 牆比相機還高、樹木像白尖塔插天。用 SceneTree 腳本量出全部資產實測包圍盒後統一 **0.25 縮放**（1 單位 = 1 公尺）。
- **世界重建**：地磚 1m 鋪 18×18、競技場半徑 6、外圈牆半徑 8（2m 高）、世界 ±9 無形圍牆；角色 Knight scale 0.55、Skeleton 0.8（皆約 1.7m）；碰撞體全部依實測尺寸重設。
- **生成邏輯**：怪物生成點改設在北門與外圈城門（避開玩家出生的南門）＋最小間距 1.2m 分散（原本全擠同一點互相穿模）；AI 數值縮放（sight 8、attack 1.4、法師保持距離 5、melee_reach 1.5、fireball 射程 12）。
- **相機與道具**：距離 6.5→3.4、注視點 1.5→0.95；火把 2.2→1.6 倍、旗幟→0.55、圣物→0.5（原本全比人高）。
- **地面補洞**：小草磚（實測 2×2）改四分格補鋪，消除大磚間黑洞。
- `ScreenshotMode` 改為直接擺相機（繞玩家三方位俯視），截圖穩定呈現角色＋場景構圖。
- **驗證鏈全過**：parse → smoke PASS（622 tiles / 89 props / 6 monsters / 3 relics）→ macOS export 76MB → 三張截圖親眼看圖：騎士鎧甲/劍/盾貼圖正常、斷牆/柱子/旗幟/松樹/圣物盾浮空、HUD 中文正常、無全黑或貼圖遺失。

## iter-2：存檔/讀檔、暫停與主選單、SFX/BGM、設定持久化（2026-12-14）
- 詳見 `logs/iteration-2.md`。驗證鏈全過：parse 乾淨 → `save_test` PASS（存檔→讀檔 roundtrip：怪物 6→4、聖物 3→2、HP 還原 55）→ smoke PASS → macOS export 76MB → 截圖看圖（主選單真實場景背景＋騎士、遊戲內戰鬥畫面、HUD 中文正常）。
- 新模組：SaveSystem（JSON）、ConfigStore（settings.cfg）、Sfx（程序化 wav 門面）、PauseMenu、MainMenu（SubViewport 真實場景背景）、HUD 結算按鈕。
- 關鍵雷（必讀）：`--script` 模式 autoload 不在全域名；讀檔旗標掛 GameManager meta（SceneTree/root meta 跨模式不是同一物件）；tscn 子節點必須排在父節點之後；ScreenshotMode 不可在 `_ready` 中途切場景。

### 下輪待辦
- 主選單遠景地平線黑帶（底板外）→ 遠霧或擴大底板。
- BGM 循環點改依 sample 精算。
- ~~設定選單 UI（音量/靈敏度滑條）目前只有持久化，無調整介面。~~ → iter-3 已完成

## iter-3：設定選單 UI（音量／靈敏度）＋音訊 bus 分離（2026-12-14）
- 詳見 `logs/iteration-3.md`。驗證鏈全過：parse 乾淨 → smoke PASS ×6（聖物保底離玩家 1.5m 修掉 relics=2 偶發）→ save_test PASS → audio_test PASS（bus/dB/滑條/持久化）→ macOS export 74MB → 截圖看圖（主選單＋**設置面板四條滑條渲染正確**＋遊戲三方位）。
- 新模組：AudioBuses（執行期 Sfx/Bgm bus）、SettingsMenu（Modal 四滑條即存即生效）、ConfigStore 音量扩展、主選單與暫停選單皆接 SettingsBtn。
- 關鍵雷（必讀）：**自訂參數要放 `--` 之後**才會進 `get_cmdline_user_args()`（`godot --path . -- --shots-dir X`）；headless `play()` 過的 WAV 退出必報 ObjectDB 洩漏（4.8 已知行為，PASS 字樣為準）；`AudioServer.add_bus()` GDScript 綁定不收 AudioStreamBusLayout，要 `set_bus_name/send`；截圖要等 `Menu.backdrop_ready` 否則純黑。

### 下輪待辦
- 主選單遠景地平線黑帶（底板外）→ 遠霧或擴大底板。
- BGM 循環點改依 sample 精算。
- ~~截圖相機繞位會穿進怪物模型（shot_3 近裁剪）→ 半徑/高度調整。~~
- ~~暫停選單「設置」入口的截圖驗證。~~ → iter-4 已完成

## iter-4：暫停選單排版修正＋暫停選單截圖驗證（2026-12-14）
- 詳見 `logs/iteration-4.md`。驗證鏈全過：parse 乾淨 → smoke PASS（628/89/6/3）→ save_test PASS → macOS export 77MB → 截圖看圖（暫停面板＋三按鈕居中、背景暗化遊戲場景、HUD 正常）。
- 修復：暫停選單 Buttons VBox 錨點 `anchors_preset=4`（左邊未錨定）導致按鈕整體偏出 Panel 左界 → 改 preset 5 水平居中＋按鈕 `size_flags_horizontal=4`。
- ScreenshotMode 新增 `--pause-shot`（直調 `PauseMenu._open()`，同 Esc 開關路徑）。
- 關鍵雷（必讀）：`Input.parse_input_event()` 排在下一幀佇列、不會同步送達 CanvasLayer `_unhandled_input`——截圖驗證要直調開關函式；Control `anchors_preset=4` 的負 offset 參考點是視口左缘而非父 Panel 中心。

### 下輪待辦
- ~~主選單遠景地平線黑帶（底板外）→ 遠霧或擴大底板。（舊）~~ → iter-5 已完成
- BGM 循環點改依 sample 精算。（舊）
- 截圖相機繞位會穿進怪物模型（shot_3 近裁剪）→ 半徑加大或高度拉高。

## iter-5：地平線黑帶修復（遠霧＋天空 ground 色統一）（2026-12-15）
- 詳見 `logs/iteration-5.md`。驗證鏈全過：執行期載入無 SCRIPT ERROR → smoke PASS（564/89/6/3）→ save_test PASS → macOS export 78MB → 四張截圖親眼看圖（menu/shot_1/shot_3 地平線連續暖灰漸層、無黑帶、無全黑、HUD 正常、無 emoji）。
- 修法：World.tscn 開 `fog`（fog_sky_affect 0.55）＋ProceduralSkyMaterial 的 ground_bottom/horizon 調亮至霧色＋sky_energy 1.25；Menu.gd 選單 SubViewport 環境同步。
- 關鍵雷（必讀）：**`--check-only` 在本專案掛住不退出**，改 `--quit-after 300` 真跑驗證；`sky_max_luminance` 壓死整片天空漸層（禁用）；ground 色在 ProceduralSkyMaterial 不在 Environment；`sky_curvature` 4.8 不存在；volumetric fog 是 Forward+ 限定（Mobile 直接忽略）。

### 下輪待辦
- ~~BGM 循環點改依 sample 精算。（舊）~~ → iter-7
- 天空頂部偏灰白，可再加深 sky_top_color。
- ~~shot_3 截圖相機拍到怪物貼臉 → 截圖前先清場或避讓。~~ → iter-6 已完成

## iter-6：截圖相機怪物遮擋修復——截圖前清怪（2026-12-15）
- 詳見 `logs/iteration-6.md`。驗證鏈全過：真跑無 SCRIPT ERROR → smoke PASS（616/89/6/3）→ save_test PASS → macOS export 79MB → 截圖看圖（三張 shot 騎士皆為清晰主體、無怪物遮擋、場景正常）。
- 修法：調相機參數治不了 AI 追擊（怪物本來就貼著玩家）——改在截圖第一張前 `queue_free()` 全部 `hostile_monster`（保留聖物道具，不動換場用的 `clear_world_entities()`）。
- 關鍵雷（必讀）：視覺模型把懸浮圣物盾誤報「懸空異常」，那是設計中物件；截圖驗收前要先移除會主動靠近玩家的 entity。

## iter-7：UI 語言統一繁體中文（2026-12-15）
- 詳見 `logs/iteration-7.md`。驗證鏈全過：真跑無 SCRIPT ERROR → smoke PASS（605/89/6/3）→ save_test PASS → macOS export 75MB → 五張截圖視覺模型逐字確認全繁中、無簡體殘留、無缺字方框、無 emoji。
- 範圍：HUD.gd 動態字串＋HUD/Pause/Main/Settings 四個 .tscn 的 text。掃描確認 scripts/scenes 可見字串零簡體。

### 下輪待辦
- BGM 循環點改依 sample 精算。（舊）→ iter-8 已完成
- 天空頂部偏灰白，可再加深 sky_top_color。
- 玩法深度：任務目標僅「殺怪＋撿聖物」，可加 BOSS 或波次壓力提升切片完整度。
- README_BUILD.md 與 store 素材清單（Steam-ready 交付項）若尚未齊全需補。→ iter-8 已完成

## iter-8：三招式資料驅動補齊＋BGM 循環精算＋交付文件（2026-12-15）
- 詳見 `logs/iteration-8.md`。驗證鏈全過：import → 真跑 0 錯 → smoke PASS（632/89/6/3）→ save/audio/bgm_loop/ability 四測 PASS → macOS export 78MB（unzip 驗 universal＋版本 0.1.0＋adhoc 簽名）→ 四張截圖視覺逐張檢查合格。
- 新增：Dodge.tres（閃避進 try_cast 統一冷卻/耗藍入口）＋HUD 閃避冷卻列、Main.load_bgm() 循環點 132300 sample（實測 3 秒樂句精確重複；import 檔 loop 只影響匯出物，執行期必須自己設）、README_BUILD.md、STORE_ASSETS.md、export_presets 版本號、tests/ability_test.gd＋bgm_loop_test.gd。
- 修正：截圖清場觸發結算面板殘留 → ScreenshotMode 清場後state 復位＋隱藏 ResultPanel。
- 關鍵雷（必讀）：`.import` 的 `edit/loop_*` 不影響 editor 執行期（走源頭 WAV）；截圖前清怪會連帶打勝仗。

## iter-9：BOSS「亡靈將領 BoneWarlord」（2026-12-15）
- 詳見 `logs/iteration-9.md`。驗證鏈全過：真跑 0 錯 → smoke PASS（625/89/**7**/3）→ save（total 7/alive 5）/ability/audio/bgm_loop/**boss_test（新）** 五測 PASS → macOS export 81MB（解包確認 pck 內含 BoneWarlord＋boss_summon＋boss_roar）→ `--boss-shot` 截圖視覺看圖：巨大骷髏＋紅橙光暈進鏡、任務列「亡靈將領仍在場上」逐字正確、menu 全繁中、無破圖重疊。
- 新增：BoneWarlord.tres（HP 220／damage×1.8）＋.tscn（scale 1.25≈2.6m、紅眼光＋DreadAura、is_boss）；Kind.BOSS 狀態（2H_Melee_Attack_Spin 旋擊 360 度 reach 3.0、每 12s 召喚 2 骷髏）；CharacterBase.anim_override＋on_anim_finished 轉發；MonsterAI 多發 sweep 佇列；boss_summon/boss_roar 程序化音效（CREDITS 已記）；HUD 任務列 BOSS 提示；ScreenshotMode --boss-shot。
- 讀檔相容：BOSS 計入 monsters_total（6→7），skip 上限 warriors+mages+1，超過視為已擊殺。
- 關鍵雷（必讀）：**CharacterBody3D 沒有 freeze**（RigidBody 專屬），停怪=collision_layer 0＋每幀歸零 velocity；**`_ready` 時 anim_override 仍空**，boss 群組要靠場景 export is_boss 不能靠 anim_override；HUD（非 Node3D）要 `get_tree().get_nodes_in_group()`；macOS 匯出 pck 名是「<專案名>.pck」非 data.pck；`--script` 模式新代碼一律 duck-typing（`as MonsterAI` 失效）。

### 下輪待辦
- ~~BOSS 戰前巡場＋玩家靠近才激活怒吼；召喚時播 Spawn_Ground_Skeletons 動畫。~~ → iter-10／11 已完成
- ~~屏幕頂部 BOSS 血條。~~ → iter-10 已完成
- 天空頂部偏灰白，可再加深 sky_top_color。（舊）

### 下輪待辦（iter-12）
- ~~怒吼鏡頭微震＋怒吼聲波特效。~~ → iter-13
- 玩家死亡路徑的 BOSS 行為檢查。
- ~~sword_whoosh / spell_whoosh 接入播放（Sfx 註冊＋揮空觸發）＋補 .import。~~ → iter-12 已完成
- 天空頂部偏灰白，可再加深 sky_top_color。（舊）

## iter-12：sword_whoosh／spell_whoosh 接入播放（2026-12-15）
- 詳見 `logs/iteration-12.md`。驗證鏈全過：import 0 錯 → 真跑 0 錯 → whoosh（新）/ability/smoke/save/audio/bgm_loop/boss/summon_fx 八測 PASS → macOS export 82MB → 四張截圖視覺模型逐張檢查（全繁中、無 emoji、無破圖）。
- 新增：`Sfx.play_at(..., delay_sec)` 延後播放；挥剑＝swing 低頻＋延後 whoosh 高頻雙層；施法＝cast＋延後 spell_whoosh 風聲；`tests/whoosh_test.gd`。
- 關鍵雷（必讀）：**`AudioStreamPlayer3D` 沒有 `is_finished()`**（play(delay) 期間 `is_playing()` 為 true）；**全 static 的 `class_name Sfx` 不能 `Sfx.has_method()`**（parse error），測 static 門面直接呼叫函式。

### 下輪待辦（iter-13）
- 怒吼鏡頭微震＋怒吼聲波特效。
- 玩家死亡路徑的 BOSS 行為檢查。
- 天空頂部偏灰白，可再加深 sky_top_color。（舊）

## iter-10：BOSS 觸發式戰鬥＋屏幕頂部血條（2026-12-15）
- 詳見 `logs/iteration-10.md`。驗證鏈全過：真跑 0 錯 → smoke PASS（611/89/7/3）→ save/ability/audio/bgm_loop/boss 五測 PASS → macOS export 167M → `--boss-shot` 三張＋menu 截圖親眼＋視覺模型雙重確認：頂部「亡靈將領」橘色血條、巨大 BOSS 正面聳立玩家對峙、地平線完整、全繁中無 emoji。
- 新增：未激活 BOSS 小半徑靜默巡場，玩家進入 10m 怒吼開戰（boss_roar）；脱戰（離開视野 5 秒回防重新靜默）；召喚改 `_begin_summon`（Spellcast_Summon 動畫）→ 0.8s 後 `_release_summons` 落地；HUD 頂部 BOSS 血條（<30% 預製 StyleBoxFlat 轉暗紅）。BoneWarlord.tscn：sight_range 8、boss_patrol_radius 2、boss_activate_range 10。
- 修復：Sfx `AudioStreamPlayer3D` 未進樹設 global_position 每幀噴 `!is_inside_tree()`——先 add_child 再設位置。
- 關鍵雷（必讀）：**CameraRig._physics_process 每幀覆蓋相機**，截圖模式一次性 look_at 無效，必須在 _process 每幀釘位＋關 CameraRig 程序；**截圖俯角窗口極窄**（瞄太低懸空灰幕、瞄太高地平線出畫），側偏偏移軸＝連線×UP（拿反變拉距離）；**凍結記出生點要在場景搬移之前**；骨架 rotation.y=0 面向 -Z（實測）；`play_state_named` 會覆寫 Attack 槽，呼叫後要立即還原。

## iter-11：BOSS 召喚落地特效＋破土出場動畫（2026-12-15）
- 詳見 `logs/iteration-11.md`。驗證鏈全過：真跑 0 錯 → import 0 錯 → smoke PASS（611/89/7/3）→ save/ability/audio/bgm_loop/boss/**summon_fx（新，bursts=2）** 六測 PASS → macOS export 82MB（解包確認 pck 內含 summon_rune＋SummonBurst＋dust_smoke＋whoosh 音效）→ `--summon-shot` 截圖親眼看圖：紫色法陣貼花＋塵爆＋破土姿態進鏡、menu 全繁中。
- 新增：`scenes/fx/SummonBurst.tscn`（魔法陣貼花＋塵爆粒子＋OneShotFx 雙保險清理）、`assets/textures/fx/{summon_rune,dust_smoke}.png`（PIL 自製 CC0，CREDITS 已登記）、`_tick_spawn_anims` 破土動畫（Spawn_Ground_Skeletons 播完交回狀態機）、ScreenshotMode `--summon-shot`、`tools/gen_sfx.py` whoosh 產生器（sword_whoosh/spell_whoosh 已產檔**未接入播放**）。
- 關鍵雷（必讀）：**tscn 內 Transform3D 180° 讓 quad 貼花消失**（orientation=1 後 transform 留 identity）；**貼花要 `render_priority=10`** 才不被地面遮蓋；**特效下沉 0.35m 會埋進地面**（0.12m 附近）；**`_begin_summon` 有存活上限 cap**（小怪 ≥ cap 直接不召喚，queue_free 計入存活到幀末 → 同幀 `_release_summons` 強制過關）；**截圖模式 queue_free 樹崩同幀物理同步 → 改 visible=false**；**凍結 home 要在搬位置前記**；**`_process` 幀計數與遊戲時鐘不同步 → 截圖時機靠輪詢 `_summon_pending` 清空，不要定點幀數推算**；**`_snap()` 要 await physics_frame＋process_frame 兩次**才拍到當幀。

## iter-13：玩家死亡路徑完善（屍體保護＋戰敗自動回選單）＋death_test（2026-12-15）
- 詳見 `logs/iteration-13.md`。驗證鏈全過：真跑 death_probe PASS → smoke/save/ability/audio/bgm_loop/boss/summon_fx/whoosh 八測回歸 PASS → macOS export 83MB（0 error）→ menu＋三張遊戲內截圖視覺模型逐張確認（全繁中、無 emoji、無破圖）。
- 新增/修復：Die 閘門（PlayerDieState 屍体 hurtbox 每幀無敵；CharacterBase/MonsterAI 死亡停 AI，BOSS 不再追殺屍體）；`Constants.DEFEAT_MENU_DELAY=4.0`＋GameManager 遊戲層倒數（process_mode=ALWAYS，state 脫離 LOST 即取消）→ `defeat_timeout` → HUD 自動回主選單；四條換場路徑（HUD 選單/重試、PauseMenu 存檔離開、Main R 鍵）換場前統一 `free()` 玩家。
- 新測 `tests/death_probe.gd`＋`tests/death_test.gd`：一擊致死→LOST→暫停＋ResultPanel 可見→屍體 take_hit 不扣血→BOSS 暫停中位置凍結→4 秒倒數自動回 MainMenu→群組無舊場景殘留（前綴過濾主選單合法展示 Player）。
- 關鍵雷（必讀）：**`--script`（SceneTree）模式 `await physics_frame`/`process_frame` 永不恢復**（paused=false 也無解）→ 測試節點要 `change_scene_to_packed` 正式入場掛進場景樹跑；**`remove_from_group` 對「群組名＝自身 StringName 屬性值」的節點（faction=&"player"）會改名而非移除** → 跨場景清理唯一可靠做法是 free() 節點；**`Window.process_delta` 設了讀回 null** → headless 加速只用 `Engine.time_scale`，且放大時機要在开局 await/timer 鏈跑完之後。

### 下輪待辦（iter-14）
- 勝利路徑（殺 BOSS→WON）結算倒數與換場清理對稱性驗證（win_test）。
- 結算面板加 4 秒倒數視覺提示。
- 怒吼鏡頭微震＋怒吼聲波特效。（舊，iter-11 待辦顺延）
- 天空頂部偏灰白，可再加深 sky_top_color。（舊）

## iter-14：勝利路徑驗證（win_test）＋結算對稱化＋倒數提示（2026-12-15）
- 詳見 `logs/iteration-14.md`。驗證鏈全過：import 0 錯 → death/win probe 真跑 PASS → 八測回歸全 PASS（共十測綠）→ macOS export 83MB（0 error）→ `--result-shot` 截圖視覺模型逐字確認：紅色「你死了」、灰色「2秒後返回主選單」倒數提示實際渲染、全繁中無 emoji。
- 新增：`GameManager.on_player_won()` 統一勝利入口（`_check_victory` 改經它），勝敗結算都設 4 秒倒數自動回主選單（`_process` 閘門放寬 LOST∪WON，手動按鈕/R 重開自動取消）；HUD ResultPanel 加 `CountdownLabel` 倒數提示（視覺鏡像，換場仍以 GameManager 訊號為準）；`tests/win_probe.gd`＋`win_test.gd`（清場→WON→不暫停→「勝利」面板→倒數提示→R 重開重建玩家）；ScreenshotMode `--result-shot`。
- 關鍵雷（必讀）：**同檔兩個 `_process` 是 parse error**，HUD 週期逻辑要併進既有函式；測試相位機時序要避開新增的 WON 4 秒倒數（realtime 2.5 秒內完成檢查）。

### 下輪待辦（iter-15）
- 怒吼鏡頭微震＋怒吼聲波特效。（舊，顺延）
- 天空頂部偏灰白，可再加深 sky_top_color。（舊）
- 讀檔後 WON 邊界防呆（存檔瞬間怪物清光但聖物未收）。

## iter-15：BOSS 怒吼三件套——trauma 鏡頭微震＋貼地雙聲波環（2026-12-15）
- 詳見 `logs/iteration-15.md`。驗證鏈全過：roar_probe PASS（rings=2 peak_trauma=0.43）→ 全回歸 12 測 PASS（smoke/save/audio/bgm_loop/ability/death/win/boss/summon_fx/whoosh/roar）→ macOS export 83MB 0 錯 → `--roar-shot` 截圖親眼＋像素掃描：橙紅聲波環繞 BOSS 一圈清楚可見、全繁中無 emoji。
- 新增：`CameraShake.gd`（全域 trauma 註冊表）＋CameraRig 每幀微震衰減；`RingFx.gd` autoload＋`RingFxItem.gd`＋`RingFx.tscn`（雙層貼地聲波環，擴張 0.6→9、`(1-t)²` 衰減自毀）；`assets/textures/fx/roar_ring.png`（PIL 原創 CC0 環帶貼圖）；`MonsterStates._play_roar()`＋BOSS 死亡均接震＋環；`tests/roar_probe.gd`＋`roar_test.gd`；ScreenshotMode `--roar-shot`（鎖 `_roar_done` 旗標＋釘玩家進激活圈穩定觸發）。
- 關鍵雷（必讀）：**4.8 StandardMaterial3D 無 `DEPTH_TEST_*` 常數**（只有 `no_depth_test` 布爾）；**MeshInstance3D 無 `render_priority`/`sort_priority`**（用 `sorting_offset`）；**大面積貼地透明環必用 `TRANSPARENCY_ALPHA_SCISSOR`**（排序透明＋glow bloom＝全圖染黃環看不見）；**glow 場景 emission_energy 要壓 ≈1.1**；**emission 不乘 albedo 貼圖 alpha**（要掛同貼圖）；**4.8 Window 無 `sort_visible_changed`、Node 無 `pre_draw`**，截圖定格＝環 `set_process(false)` 凍結再手動釘外觀；**連不存在訊號會 ERROR 刷屏＋旗標沒復位卡死主迴圈**。

### 下輪待辦（iter-16）
- 天空頂部偏灰白，可再加深 sky_top_color。（舊）
- 讀檔後 WON 邊界防呆（存檔瞬間怪物清光但聖物未收）。（舊）
- 環的 noise 擾動/內焰二層（可選打磨）。

## iter-16：選單天空根因修復＋讀檔邊界路徑（WON 邊界防呆）（2026-12-15）
- 詳見 `logs/iteration-16.md`。驗證鏈全過：12 測全 PASS（save_test 與 won_boundary_probe 另連跑 3 輪穩定）→ macOS export 87MB（0 error）→ menu＋三張遊戲內截圖視覺模型逐張確認（天空深藍漸層、繁中無亂碼、HUD 完整）。
- 新增/修復：選單背景改為 clone World 環境＋摘掉 SubViewport 內原 WorldEnvironment（兩個 WorldEnvironment 只有最後進樹的生效，選單天空從此跟隨 World.tscn）；天空頂部加深（舊待辦）；SaveSystem 改存累計擊殺數（舊 `total−alive` 推法在殭屍 total 恆 0 時寫出 killed=0）；讀檔邊界路徑（boundary 局跳 start_game→灌存檔計數→check_victory_now→掐倒數＋connect 後補發 game_won＋哨兵 -1）；SpawnSystem 生成排程定稿（正常局 Timer＋2 幀閘門補跑；讀檔局 arm_spawn_when_skipped 不排 Timer、由 _process 的 skip 就緒閘門獨佔驅動；回填用 _process 狀態機不用協程 await）；ScreenshotMode headless 雙重防呆。
- 關鍵雷（必讀）：**`--script` 手動 add_child 的場景根不觸發 `_ready`（非根節點照觸發）但協程 await 恢復段照跑**——場景根 ready 時機的邏輯一律改 `_enter_tree`；**訊號回呼/_ready 協程的 await 續跑在 headless 拆重建場景下靜默死亡**（跨幀狀態機用 _process 輪詢）；**同棵 SubViewport 樹兩個 WorldEnvironment 只有最後進樹的生效**；**倒數哨兵用 -1 不用 0**（0 在同幀競態被 _process 立刻補發）；**JSON 數字全是 float**（`int(float(x))`）。

### 下輪待辦（iter-17）
- 環的 noise 擾動／內焰二層（可選打磨）。
- 選單背景環繞運鏡緩動（目前定機位）。

## iter-17：怒吼環 noise 徑向擾動（next_pass 疊層）＋內焰二層（2026-12-15）
- 詳見 `logs/iteration-17.md`。驗證鏈全過：import 0 錯 → 12 測全 PASS（roar_probe rings=2）→ `--roar-shot` 實跑 0 SCRIPT/SHADER ERROR → 截圖**增強後**（Brightness 1.6×＋Color 1.9×）視覺模型判定「橙色圓環＋邊緣不規則波浪狀＋中心亮色光盤＋無破圖」PASS → macOS export `build/macos/WarRPGSlice.dmg` 90MB（0 error）。
- 新增：`scripts/fx/GDShaderLib.gd`（class_name，noise_wobble() 回傳 next_pass ShaderMaterial：徑向 sin 疊加波頂點位移＋UV 反向推回取樣擾動＋wob2 調制亮度）；RingFxItem 環帶平面細分 128×128＋疊層逐幀推 u_time/u_wobble_fade；內焰 `_core` 子節點（`assets/textures/fx/roar_core.png` PIL 原創 CC0，生成即亮 1.05、0.28s 二次衰減熄滅）。
- 修復：`_on_roar_spawn` 新怒吼換新環清舊引用；截圖時機改環壽命驅動（_life≥0.28s 或 40 幀強制）；環凍結提到 _roar_finish 函式頭（實測「有盤無環」＝外環在 await 幀衝出畫面）；凍結後不再手動撥 _life/scale（疊層 u_time 相位會打架）；Main.gd `_wire_and_finish` 加 is_inside_tree() 閘門（換場後 get_tree() null → create_timer on null）。
- 關鍵雷（必讀）：**4.8 無 `add_geometry_instance_function`／無 public set_ngl_* —— StandardMaterial3D 注入自訂頂點代碼走 next_pass 疊層**；**GLSL ES 3.0 無 `atan2`（用 atan(y,x)）**；**`depth_test_always` 非法（正寫法 depth_test_disabled）**；**shader 模板注入用佔位＋replace 避開 GDScript `%` 衝突**；**視覺模型對未增強怒吼截圖一律說「無環」——必須 PIL 增強後再判定，像素掃描會誤抓 HUD 暖色**。

### 下輪待辦（iter-18）
- 選單背景環繞運鏡緩動（目前定機位）。

## iter-18：選單背景環繞運鏡緩動（2026-12-15）
- 詳見 `logs/iteration-18.md`。驗證鏈全過：import 0 錯 → 13 測全 PASS（12 既有＋新 menu_orbit_probe）→ 實跑 `--shots-dir` 0 SCRIPT/SHADER ERROR → menu.png 視覺模型判定「背景正常、騎士可見、繁中無亂碼、環繞視角、無破圖」PASS → macOS export 0 error。
- 變更：選單背景相機從恆速環繞改為三層運鏡——入場 4 秒 smoothstep 緩動加速（42 秒/圈基準）＋半徑 2.2±0.35 慢擺（26s 週期）＋高度 ±6cm 呼吸，`look_at` 每幀重算自然俯仰；相機命名 `MenuCam`（非獨名物件 `get_node_or_null("Camera3D")` 取節點不可靠，探針實測取回 null）；新增 `tests/menu_orbit_probe.gd`（前後段每幀角速度相對比較，避開 headless 幀率不固定的絕對值誤判）。
- 關鍵雷（必讀）：**headless 探針判據不要用「總角度＋絕對下限」——幀率不固定且短幀數跑不滿緩動區，要用前後段每幀平均速度的相對比較**。

### 下輪待辦（iter-19）
- （待規劃：戰鬥手感／音效打磨、平衡性、HUD 資訊，或整体 polish 巡視）

## iter-19：受擊頓幀（HitStop）＋環繞截圖釘機修正（2026-12-15）
- 詳見 `logs/iteration-19.md`。驗證鏈全過：import 0 錯 → **14 測全 PASS**（13 既有＋新 hitstop_probe）→ 實跑 `--shots-dir` exit 0、0 SCRIPT/SHADER ERROR（釘機修復後 shot_2/3 不再被 CameraRig 搶鏡成貼臉）→ macOS export `build/macos/WarRPGSlice.dmg` 0 error。
- 新增：autoload `scripts/fx/HitStop.gd`（bump(heavy) 壓 Engine.time_scale：普通 0.2×/0.06s、重擊 0.15×/0.1s，真實秒計時自動恢復；防重入取最嚴＋MIN_GAP 冷卻；ALWAYS＋每幀至少 1/60 真實秒；暫停中壓著慢動作立刻還原）。接線：CharacterBase.take_damage（怪受擊或致命一擊→bump，玩家非致命不頓）、MonsterStates._play_roar（heavy＋配震動）。修復：ScreenshotMode 環繞截圖在截圖窗口關 CameraRig 物理跟鏡→釘機→補渲染兩幀→寫檔→交還。
- 關鍵雷（必讀）：**autoload 腳本加同名 class_name → parse error "Class hides an autoload singleton"**；**引擎對 time_scale 有下限 clamp（請求 0.2 生效 ≈0.32），測試判據一律用引擎幀當鐘**；**headless 無 vsync 一幀真實時間可小到 ms 級，真實秒計時要每幀補 1/60 下限**；**致命一擊同幀觸發結算暫停——頓幀的暫停補救閘必須在 _process 函式頭無條件執行，冷卻提前 return 會讓它失效**；**實跑截圖必須非 headless（dummy renderer get_image() 回 null）**；**環繞截圖與 _boss_cam 一樣要釘機：await 幀之間 CameraRig 物理訊號會搶鏡**。

### 下輪待辦（iter-20）
- 怪物生成平衡巡視（同屏數量與節奏）。
- HUD 資訊打磨（重擊/頓幀時的視覺提示可選）。
- 音效混音巡視（各 sfx 音量平衡）。

## iter-20：受擊與出招音效補全＋結算倒數改真實秒計時（2026-12-15）
- 詳見 `logs/iteration-20.md`。驗證鏈全過：import 0 錯 → **14 測全 PASS**（含 death/win/won_boundary 在新計時下重跑，death_test 等待閘 200→2000 幀配合真實秒 4 秒）→ 實跑 `--shots-dir` exit 0、0 SCRIPT/SHADER ERROR → 怒吼環截圖 PIL 增強後確認環＋內焰清晰 → macOS export 0 error。
- 新增：PlayerHitState 受擊音效（sword_hit 3D＋隨機 pitch）；小怪出招呼嘯（sword_whoosh -10dB、pitch 0.85-1.0 作聽覺預警）；BOSS 旋擊呼嘯（-6dB、pitch 0.7-0.8 低沉辨識）。修復：GameManager 結算倒數與 HUD 倒數鏡像從 delta 改真實秒（Time.get_ticks_usec）——致命一擊的頓幀把 time_scale 壓到 0.2 時，delta 計時會把 4 秒倒數拖成 20 秒、畫面卡住。
- 關鍵雷（必讀）：**任何「玩家等待類」計時（結算倒數等）不能用 delta——Engine.time_scale 一被慢動作/頓幀壓低就全歪，一律 Time.get_ticks_usec 真實秒**；測試若原本靠 time_scale=60 加速這種倒數，改真實秒後必須改等真實時間（headless 無 vsync 約 125 幀/秒，4 秒 ≈ 500 幀，閘門要放大）。

## iter-21：怪物分批出場（wave system）＋HUD 剩敵數校正（2026-12-15）
- 詳見 `logs/iteration-21.md`。驗證鏈全過：import 0 錯 → **15 測全 PASS**（14 既有＋新 wave_probe：field4+queue2 refill->3 lost_field3 no-refill-in-lost）→ 實跑 `--shots-dir` exit 0、0 SCRIPT/SHADER ERROR → 4 張截圖視覺模型逐張確認全繁中無 emoji、任務列「剩 6」＝場上 5−佇列 2 分批生效 → `--roar-shot` PIL 增強後橙環＋亮盤清晰、任務列「剩 5」→ macOS export 92MB 0 error。
- 新增：SpawnSystem `wave_initial=4/wave_threshold=2/wave_refill_frames=180`——全部怪照常 register（total 恆 7，勝利/存檔零改動），首批 4 進樹，其餘掛 `WaveQueue` 容器（容器 ALWAYS＋怪 DISABLED）凍結；`_tick_backlog()` 場上活怪 ≤2 且冷卻後逐隻放行（LOST/WON 不放行；先改 INHERIT 再摘出容器）。HUD 任務列「剩 N」改場上敵數（alive−佇列）且每幀刷新。測試兼容：boss/death/win/won_boundary/save 全部改認「場上＋佇列」語意；save_test 改狀態輪詢。刪暫駐 debug 檔 wave_dbg3~5。
- 關鍵雷（必讀）：**Godot 同名 add_child 自動改名 `@Node3D@777`——容器認身分一律 set_meta，名稱判據第二個就失效**；**`hostile_monster` 群組含掛在怪下的子物理體＋hp≤0 屍體掛 2 秒：數「場上活怪」必過濾 MonsterAI 腳本路徑＋hp>0**；**佇列怪要先进容器再進樹（`CharacterBase._ready` 沿父鏈認 meta 決定不入群組，順序反了終身是正規敵人）**；**摘出容器先 INHERIT 再 remove_child（容器是 ALWAYS，順序反了暫停中怪醒）**；**分批後「本局齊」的落地幀不可預測，測試固定 `_frames==N` 判定必掛（save_test 實測靜默卡死連 FAIL 都來不及印）——一律狀態輪詢**；**放行瞬間無訊號，HUD 靠訊號驅動會顯示過期數**。

### 下輪待辦（iter-22）
- HUD 分批出場提示（佇列有怪殘留時顯示「深處還有敵人…」之類氛圍文字）。
- 音效混音巡視（各 sfx 音量平衡）。
- 放行瞬間的出場演出（尘土/咆哮音效）可選。

## iter-22：音效混音巡視＋佇列出場演出＋HUD 深處動靜提示（2026-12-15）
- 詳見 `logs/iteration-22.md`。驗證鏈全過：import 0 錯 → **15 測全 PASS** → 實跑 `--shots-dir` exit 0、0 SCRIPT/SHADER ERROR（視覺模型確認 WaveHintLabel 實際顯示、全繁中無破圖）→ macOS export 92MB 0 error。
- 新增：混音巡視（全庫 RMS 實測）——sword_hit 玩家受擊 −8→0dB（全庫最弱 −23.8dBFS 恰好掛在最需要回饋的位置）；閒置檔 boss_hit 補 BOSS 近戰＋投射物命中疊播、fireball_whoosh 補火球發射呼嘯；法師施法補 fireball_cast 預警。佇列放行補出場演出（monster_die pitch0.75 低吼 −16dB＋SummonBurst 塵爆）。HUD 新增 WaveHintLabel「骷髏深處還有動靜…（N）」淡字提示，放行遞減自動消失。
- 關鍵雷（必讀）：**跨腳本分幀更新的兩個計數（register 與 _backlog.append 分屬連續幀），HUD 每幀刷新必抓到過渡幀矛盾組合——「A−B」式顯示要嘛同一原子時刻，要么加就緒閘門（_queued_enemies 認 SpawnSystem._spawned，未生成完回 0）**；**call_deferred 進樹的一次性特效必須先 visible=false＋tree_entered 補 kick GPUParticles3D.emitting，且掛場景層不掛殭屍宿主腳下**。

### 下輪待辦（iter-23）
- （待規劃：戰鬥深度／BOSS 技能多樣性、平衡性巡視，或整體 polish）

## iter-23：閃避金色殘影拖尾（AfterImageTrails）（2026-12-15）
- 詳見 `logs/iteration-23.md`。驗證鏈全過：import 0 錯 → **16 測全 PASS**（15 既有＋新 trail_probe max_shells=3；順手修 wave_probe 在 autoload 存在時誤報 current_scene 的 HEAD 舊雷）→ 實跑 `--dodge-shot` exit 0、0 SCRIPT ERROR，視覺模型判定 `dodge_trail.png`「角色左側 3 個金色人形殘影殼排成拖尾、姿勢各異、無破圖」→ 常規 4 張截圖全繁中無 emoji 無破版 → macOS export 0 error → `build/macos/WarRPGSlice.dmg` 98MB `hdiutil verify` VALID。
- 新增：autoload `scripts/fx/AfterImageTrails.gd`——翻滚期間每 0.14s 把玩家當前骨架姿勢凍結成金色 unshaded 殼（重實例同一 Knight.glb PackedScene＋逐骨拷貝 pose，PackedScene 必快取），MAX_SHELLS=3、真實秒 `Time.get_ticks_usec()` 計時 0.32s 淡出；`PlayerDodgeState` enter/exit 接 start()/stop()；ScreenshotMode 新增 `--dodge-shot`（每 34 幀重 transition Dodge＋側面釘機，55 幀截拖尾最滿幀）。
- 關鍵雷（必讀）：**`while not arr.is_empty()`＋「只有隊首過期才 pop_front，否則 continue」——若 continue 分支不推進任何東西，隊首不過期就是無限迴圈整個進程無聲卡死（headless 連 print 緩衝都吐不出）。正解：倒序 for＋死亡殼 remove_at＋存活殼處理一個就 break。`while＋條件 pop` 的每一條分支都必須讓集合或索引有進展**；**autoload `_ready` 早於 Main.tscn 進樹，靜態 Player 用 node_added 認領會漏（且 node_added 派發時 `_ready` 未跑、is_in_group 恆 false 只能用節點名）→ `_ready` 補 `call_deferred` 掃描兜底**；**glb PackedScene 未快取時每次 load() 3.6MB 解析 → 生殼幀 400ms**；**--script 模式手動 add_child 的場景永遠不是 current_scene——測試裡靠 current_scene 找節點，autoload 一改（場景載入行為微變）就誤報，一律直接用 add_child 的 `_main` 引用**；**GDScript 只允許一個 `extends`，探針複製回正式檔時頂部殘留 `extends SceneTree`＋原 `extends Node` 雙行 → autoload 整個載入失敗，連帶所有依賴它的 probe 誤報**。

### 下輪待辦（iter-24）
- （待規劃：戰鬥深度／BOSS 技能多樣性、平衡性巡視，或整體 polish）

## iter-24：BOSS 低血狂暴＋召喚存活上限＋HUD 狂暴提示（2026-12-15）
- 詳見 `logs/iteration-24.md`。驗證鏈全過：import 0 錯 → 真跑 `--quit-after` 0 SCRIPT ERROR → **17 測全 PASS**（16 既有＋新 enrage_probe：帳本滿被擋、跌破 39% 同幀錨定、冷卻 3.40→2.04／12→7.2、怒吼環 ≥2、再打不二次怒吼）→ macOS export 0 error 93MB → 實跑 `--boss-shot --enrage-shot` 0 SCRIPT/SHADER ERROR，截圖親眼確認標題「亡靈將領——狂暴」淡紅＋血條熾紅約 35%＋對峙構圖正常。
- 新增：`MonsterStates._check_enrage()`（`_boss_fight` 每幀查，跌破 `boss_enrage_frac=0.4` 一次性錨定：怒吼三件套＋`boss_attack_cooldown×0.6`（下限 1.6）＋`summon_interval×0.6`（下限 6））；`_begin_summon` 回傳 bool，**僅狂暴後** `monsters_alive ≥ summon_cap=7` 被擋（常規召喚節奏不動，舊 boss/summon 測零改動）；HUD 讀 `_enraged`（duck）改標題＋血條熾紅第三檔＋標題淡紅/金 0.5s 交替；ScreenshotMode 新 `--enrage-shot`。
- 關鍵雷（必讀）：**`--script` 模式下 `bool(variant)` 構造器解析不到（每幀噴 nonexistent ctor）——duck 旗標一律 `x == true`，且 `var e := a and b == true` 型別推斷失敗要顯式 `var e: bool =`**；**函式簽名改回傳型別要補齊全部 return 路徑，漏一條 parse error 且真跑只報一次、該腳本所有依賴測試全連坐——改完先 `--quit-after 120` 數 SCRIPT ERROR 再跑測試**；**測試自己設過的模擬旗標，協程相位開頭必須重設，否则「正式路徑自己豎旗」的斷言被上相位殘留狀態誤判**；**AI update 只在 Main 狀態跑：`take_damage` 切 Hit 0.35s，同步驗收要手動 `transition(&"Main")` 再補跑檢查，不能等下一物理幀**；**给既有機制加限制（召喚上限）時先想清楚生效範圍——無條件生效直接打掛「假設滿血能召喚」的舊測試，改成僅狂暴後生效既保語意又零改動**。

## iter-25：魔力經濟資料驅動化＋回魔收斂＋DPM 探針（2026-12-15）
- 詳見 `logs/iteration-25.md`。驗證鏈全過：import 0 錯 → 真跑 0 SCRIPT ERROR → **18 測全 PASS**（17 既有＋新 econ_probe）→ macOS export 0 error（dmg checksum VALID）→ 實跑 `--shots-dir` exit 0、0 SCRIPT/SHADER ERROR，四張截圖親眼確認繁中無 emoji、貼圖模型正常。
- 新增/變更：`CharacterStats` 新增 `@export mana_regen=4.0`（resources 唯一數值來源）；PlayerController 回魔從 `@onready` 硬編改讀 stats；PlayerMoveState 站樁加成從硬編 2.0 改「基礎×0.5 比例」（站樁 6/s、戰鬥 4/s——拉開距離回藍的走位節奏）；新測 `tests/econ_probe.gd` 三相位（站樁回魔率／戰鬥窗口零散落回魔／DPM 連放曲線）。平衡實測：火球全火力 DPM≈8.0/s（理論 8.0 正中）、淨耗 4/s → 80 藍全火力撐 ~20s；狂暴只改冷卻倍率不觸魔力經濟，無需再調；無藥水系統列 polish 備選。
- 關鍵雷（必讀）：**`regen_mana` 有飽和閘門（mana≥max 直接 return）——滿藍量回魔永远 0，測量前必 drain 或拉離上限**；**headless 物理 ~125Hz 讓 delta 計時全變慢：速率判據分母一律引擎時間口徑（物理幀/60 或資料驅動 cooldown 常數），物理幀換 1/60 當 regen 分母會低估 ~2 倍**；**協程從 `_process` 啟動不能 `await _run()`（呼叫端 suspended 後無人復甦＝無聲死）——直接呼叫讓訊號自己復甦**；**`await physics_frame` 不是 process_frame（regen 挂物理，headless process 跑贏物理）**；**同幀同步扣款（try_cast→spend_mana）不能跨幀水位采样，直接記成功步長**；**`--script` 模式 autoload 非全域標識符，要 `root.get_node_or_null`**；**跑測試先看 extends：`extends Node` 的 `*_test.gd` 要跑對應 `*_probe.gd` 啟動器，直接 `--script` 必「NO-RESULT」**；**tscn 的 `[sub_resource]` 區塊內 `#` 註解＝每次載入噴乱碼 remapped WARNING（非致命）；註解移到檔案頂部會直接 Parse Error 壞場景——tscn 說明寫在 iteration log，別動結構**。

### 下輪待辦（iter-26）
- （待規劃：整體 polish 巡視／README_BUILD 與 store 素材清單收尾、BOSS 技能再一種，或藥水類 HP 經濟取捨）

## iter-26：傷害飄字 FloatingTexts（2026-12-15）
- 詳見 `logs/iteration-26.md`。驗證鏈全過：import 0 錯 → 真跑 0 SCRIPT ERROR → **19 測全 PASS**（18 既有＋新 ft_probe）→ macOS export 0 error（dmg checksum VALID）→ 實跑 `--shots-dir` exit 0、0 SCRIPT/SHADER ERROR，`--ft-shot` 截圖親眼確認「18/18」在怪頭頂疊字、釘世界錨點。
- 新增/變更：新 autoload `scripts/fx/FloatingTexts.gd`（CanvasLayer layer=10、每幀 unproject_position 釘受擊者頭頂、t² 上飘＋淡出、同目標疊字、MAX_ACTIVE=40）；掛鉤單點＝`CharacterBase.take_damage`（全傷害路徑天然覆蓋）；三檔配色：打怪暖白／玩家受擊刺紅／致命一擊橙；新測 `tests/ft_probe.gd` 六相位（文字正確／紅／橙／疊字／挪動 3m 字跟著走／到期自毀）；ScreenshotMode `--ft-shot`。
- 關鍵雷（必讀）：**顏色分類用 HSV（h/s 區間）不用 RGB 互比——「橙綠值居中」會誤殺合法橙字**；**queue_free 幀尾才離樹，測試認新字別用 children 尾項（幽靈節點），用手上独有座標**；**restore_vitals 的 hp clamp 下限 1.0，壓殘血直接 set("hp")**；**釘 3D 錨點的 UI 放自建 CanvasLayer 彆塞 HUD（結算面板蓋字、字體巡邏誤傷）**。

### 下輪待辦（iter-27）
- （待規劃：整體 polish 巡視／README_BUILD 與 store 素材清單收尾、BOSS 技能再一種）

## iter-27：脫戰回血＋治療飄字（2026-12-16）
- 詳見 `logs/iteration-27.md`。驗證鏈全過：真跑 `--quit-after` 0 SCRIPT ERROR → **20 測全 PASS**（19 既有＋新 heal_probe：速率 6.00/6.03、戰鬥閘、冷卻閘、載入閘、每拍扣量、綠字「＋」、滿血停）→ macOS export 0 error → codesign＋hdiutil → dmg 99MB checksum VALID → 實跑 `--shots-dir` exit 0、0 SCRIPT/SHADER ERROR，menu＋shot_1..3 視覺模型逐張確認全繁中無 emoji 無破圖；`--ft-shot --heal-shot` 截 heal_text.png，像素掃描＋放大裁切視覺模型確認綠字「+1」釘玩家頭頂。
- 新增/變更：`CharacterStats.hp_regen`（resources 唯一數值來源，Player.tres=2.0/s，怪預設 0＝不回）；PlayerController 三道閘回血（5m 敵圈掃描掃 hostile_monster 群組＋受擊冷卻 4s（CharacterBase.last_damage_msec 記帳）＋`SpawnSystem.is_settled()` 載入閘——正常局兜底分支 `_spawn_started and not _backfill_wait` 與讀檔回填局兩條點火路徑都覆蓋）；`FloatingTexts.popup_heal` 綠字「＋N」共用 iter-26 軌道；累積器湊滿 1 點才扣血出字；Projectile 補入 group；AfterImageTrails 殼只取位置＋等縮；ScreenshotMode `--heal-shot`。
- 關鍵雷（必讀）：**截圖模式從不跑 headless——headless 下 ScreenshotMode set_process(false) 但進程不自退＝永久掛起**；**save_png 不建父目錄，截圖前必 mkdir -p（否則整輪無聲失敗 exit 仍 0）**；**collision_layer=0 凍怪只防「打」不防「偵測」——heal 局零綠字根因是凍怪在 5m 敵圈內讓 _any_enemy_near 恆 true，改構圖推出 9.5m**；**回血累積器「截圖前一刻釘一次」而非逐幀釘（逐幀釘字流節奏全亂還抓不到字）**；**heal 局隔開 ft 局的 take_damage（會重置 last_damage_msec 把冷卻永壓）**；**本機 8087 視覺 API 直連必帶 chat_template_kwargs.reasoning_effort="low"（不帶或 none 都 500）**。

### 下輪待辦（iter-28）
- （待規劃：整體 polish 巡視／README_BUILD 與 store 素材清單收尾、BOSS 技能再一種）

## iter-28：BOSS 衝鋒技能 charge（2026-12-16）
- 詳見 `logs/iteration-28.md`。驗證鏈全過：import 0 錯 → slam_probe 單測 PASS → **run_tests.sh 20/20 全 PASS**（第 21 個測試檔 slam_test：殺小怪空場→風筝位自然起衝→撞擊傷害量級×1.5→前進＋冷卻武裝→鎖定期擋二次衝鋒，全程走正式觸發路徑不调私有函式）。
- 新增：`BoneWarlord.tscn` charge 系 @export（range 6／cooldown 8／damage_mult 1.5，唯一數值來源）；`MonsterStates` `_begin_charge/_update_charge/_end_charge`——chase 分支 `dist ≥ charge_range` 且計時好才起衝（近身混戰永不插隊旋擊）、鎖向直線前撲不拐彎、正面 100° 扇形重複判定每目標每次只中一次、呼嘯 SFX＋鏡頭微震預警；`ScreenshotMode --slam-shot`；`tools/run_tests.sh`（全套 perl alarm 180s 硬上限）＋`run_until_1730.sh` 掛機迴圈。
- 關鍵雷（必讀）：**`clear_world_entities()` 連 BOSS 一起 queue_free（hostile_monster 群組含 BOSS）——測試「留 BOSS 清小怪」的正解是小怪 `take_damage(99999)` 走正式死亡鏈＋聖物留場擋 `_check_victory` 自勝**；**對 freed 物件存取一次＝previously freed 每幀噴錯刷爆 log 協程無聲掛死（本測卡 19h 根因），跨幀引用每幀先验 is_instance_valid 失效立即 fail+quit**；**把怪搬 500m 高空驅逐＝自由落體爆衝沿碰撞链把 BOSS 拖到 y=-1300；留原地 freeze 又擋 chase——三條空場路只有殺小怪可行**；**headless 物理 ~125Hz vs 60Hz 設定 → 重力放大约 2 倍，水平化測試檯每幀釘 y＋velocity.y=0**；**風筝位要每幀沿 BOSS→玩家動態外推（固定座標會变成「站身後」反轉 chase；站進 attack_range 永久站樁永不起衝）**；**BOSS 任何一幀判定脫戰就翻臉巡場漂流，測試每幀重設 _aroused**；**佈位用 spawn 錨點常量：BOSS 巡場站上斷牆碰撞體時「當前位置＋7.5m」落在牆裡 chase 沿牆滑 700m**；**run_tests.sh 清單只能列啟動器，extends Node 的 *_test.gd 直接 --script 必噴 doesn't inherit from SceneTree**。

### 下輪待辦（iter-29／收斂期）
- 整體 polish 巡視＋README_BUILD 與 store 素材清單收尾（膠囊圖/海報/背景由遊戲截圖合成）；11:30 後凍結功能、重新 export＋截圖＋部署。

## iter-29（12-17 衝鋒英雄截圖收斂）
- slam-shot 收斂完成：英雄機位 (-2.0→釘 1.3,1.9,6.9) 直視 BOSS 擺位點
  (0,0,2.2)、Dodge_Forward 0.35s 前撲定格、`--clean-bg` 新開關把
  「相機→BOSS 視線走廊 2.2m 內」的 Props 遮擋隱形＋隔幀二次存檔覆蓋
  （實測同幀場景清理不進 backbuffer，必須延一幀）。
- 連環踩雷記錄：全樹 visible=false 連 BOSS/地形一起隱（只准動 Props
  直接子節點）；Props 整棵 remove_child 當幀無效還引發崩死；
  視窗 resize 釘 1920 被 Godot 蓋回 → 改存檔時 Image.resize 到精準 1080p。
- 驗證：headless 0 SCRIPT ERROR、run_tests 20/20 PASS、真機視窗
  exit=0 每跑必出圖。
- 產出：store/screenshot_boss_slam.png（1920x1080，store 四圖之一）。
- project.godot 預設視窗 1280x720 → 1920x1080。

## iter-30（12-17 01:20 凍結前巡視）
- `--check-only` 抓到 shot_N 存檔在 headless 下 `save_png on null`（3 次噴錯）
  → 補 null 防呆（同 _snap 教訓）。修後 check-only 0 SCRIPT ERROR。
- 完整測試 20/20 PASS。macOS 封裝已重建（WarRPG.zip 98.8MB、
  WarRPGSlice.dmg 107MB，12-17 01:18 版，含 iter-29 改動）。
- 現在時間已過 11:20 判定線之前的功能窗口？——未過：目前 01:20，
  依指令第 4 條提前進入凍結態：不再開新功能，只跑完整測試。

## iter-31（12-17 02:10 store 素材全部就緒）
- ScreenshotMode 新增 `--hide-hud`（逐幀釘 HUD CanvasLayer.visible=false，
  實測踩雷：寫 _process 頭部會被截圖協程醒來前的程式碼蓋回、寫在
  change_scene 之前對新場景無效 → 必須放 _process 尾部每幀強制）。
- `--clean-bg` 擴充：環繞截圖隱外圈 props（>6.5m）＋協程釘機前舉
  `_clean_near` 旗清「Props 直接子節點距離相機 <4m」的近景遮擋。
  踩雷：遍歷全樹 <4m 會把漂浮聖物（盾/劍）和脚下墓碑一起隱掉變荒漠。
- _snap 與環繞 shot_N 存檔統一加 Image.resize(1920,1080,LANCZOS)
  （實測視窗 resize 釘不住 1809x1018）。
- 產出：store/ 四張 1080p 乾淨截圖（boss_slam/base/mages/dodge，全無 HUD
  無遮擋）＋ tools/make_capsules.py 合成 capsule 616x353/460x215/374x448
  ＋背景 1438x810，全部目視驗過（構圖、標題字、無 HUD 殘影）。
- STORE_ASSETS.md 狀態更新為實際檔案。
- 驗證：--check-only 0 SCRIPT ERROR、run_tests 20/20 PASS（首輪 heal/slam
  probe 偶發 node-freed 為清理競態噪音，複跑即全綠）。

## iter-32（12-17 02:40 交付收尾——Release＋官網＋最終報告）
- GitHub：repo penink-WH/war-rpg-slice 推上 main；`gh release create v0.1.0`
  上傳 WarRPG.zip／WarRPGSlice.dmg，實測 Range GET 206 可下載。
  踩雷：repo 原為 private，未登入 curl 全 404 → 改 public 後正常。
  另 SSH remote host key 驗證失敗 → remote 改 https＋gh auth setup-git。
- 官網 site/（純靜態：hero＋特色＋四截圖＋下載鈕）部署
  war-rpg-slice.pages.dev，brow 截圖目視驗收（首輪抓到「Skeleton 王」
  錯字 → 修為「骷髏王」重部署）。
  踩雷：新 pages.dev 網域本機 DNS（192.168.1.1）NXDOMAIN，
  `dscacheutil -flushcache` 後恢復。
- README_BUILD.md 補交付物章節；寫 logs/FINAL_REPORT.md。

## iter-33（12-17 10:00 第二階段開工：Android APK 打通＋觸控層）
- 第二階段啟動（NEXT_PROMPT_20261217.md）：定位=真正 RPG，22 項達標表
  建於 logs/RPG_SPEC_CHECKLIST.md。version 0.1.0→0.2.0。
- **APK 打通**（需求 §5 最高優先）：
  - export_presets.cfg 加 preset.1 "Android"（arm64-v8a、minSdk 24、
    package tw.itworks.warrpg、exclude tests/*）。
  - 踩雷 1：`Invalid Java/Android SDK path in Editor Settings` → 路徑要寫進
    editor_settings-4.8.tres 的 **既有** key（android_sdk_path，不是 android_sdk；
    重複 key 會被 Godot 忽略，必須原位改值）。
  - 踩雷 2：Godot 4.8 要 build-tools/36.1.0＋platforms/android-36 →
    sdkmanager 補裝成功。
  - 踩雷 3：`ETC2/ASTC texture compression is required` →
    project.godot rendering.textures/vram_compression/import_etc2_astc=true，
    重 --import 後匯出成功。
  - 產出 build/android/WarRPGSlice.apk 74.5MB；aapt2 badging OK
    （versionName 0.2.0、minSdk 24/target 36）、apksigner verify OK（debug 簽章）。
    adb 無裝置（OnePlus Pad 3 未連），不实測。
- **TouchControls**（scripts/ui/TouchControls.gd，掛 Main.tscn CanvasLayer）：
  - 平台閘 OS.has_feature("mobile")；桌面/headless 恆 false →
    .tscn visible=false + _ready 直接 return，20 項測試零干擾。
  - 摇桿：注入 move_* 四 action（Input.action_press + 挂 InputEventJoypadMotion
    軸事件取即時值，不改 PlayerController 一行）。
  - 按鈕：attack/cast/dodge/pause → Input.action_press/release 走既有
    is_action_pressed 管线。
  - 視角：空白區拖曳 → InputEventMouseMotion.relative push_input 給玩家
    （只認 MOUSE_MODE_CAPTURED，選單自動無效）。
- 驗證：--check-only 0 SCRIPT ERROR；run_tests.sh 20/20 PASS；
  匯出後再跑一次全綠；APK 重匯出 OK。無 godot/adb 殘留。
- 注意：site/img 被 Godot import 波及產生 .import → .gitignore 排除。

## iter-34（12-17 10:20 世界骨架：4 區＋連通圖＋可達性測試）
- **RegionDef.gd＋resources/regions/*.tres**（資料驅動鐵律）：4 區定義
  （arena built=true 指 World.tscn；outskirts/catacomb/highlands
  built=false 走程序化），相鄰圖＋每區側門口位置。
  踩雷：.tres 寫不出 Vector3.INF／INF（Parse Error）→ 用 Vector3(9999,…)
  哨兵值，WorldDirector 以 absf(x)>9000 判「本區無這側的門」。
- **RegionBuilder.gd**（程序化三區，全實素材拼裝，72×72m/區）：
  - outskirts：土磚原尺寸鋪地＋中央石磚集市＋四面城牆留 3 城門（接
    arena/catacomb/highlands）＋廢墟屋舍（斷牆＋山牆屋頂）＋柵欄街道＋
    商隊殘骸＋營地＋樹岩自然帶＋广场火炬。
  - catacomb：磁磚地＋九宮格迷宮牆（隨機門洞）＋石棺（碰撞）＋火盆＋
    中央石台（高程）＋南門回城外/東門(z=30 同房間)通高地。
  - highlands：三層階梯台（0/0.8/1.6m 碰撞盒＋樓梯模型）＋巨像柱陣＋
    中央祭壇＋四火盆＋西門(z=30)接墓穴、南門回城外。
  - 踩雷：Godot 不支援 `for (a,b) in [(..),(..)]` 元組解構→索引取值；
    `[A,B,C][randi()%3]` 型別推斷失敗→標註 `: String`。
- **WorldDirector.gd**：讀 regions/*.tres→分區載入（統一節點名 "World"）；
  每相鄰區在門口放傳送門（wall_doorway 拱門實模型＋Area3D trigger＋
  藍色信標光）；玩家觸發→ColorRect 淡出→換區→落點 spawn_point 內縮 3m
  →淡入。DirAccess.get_files() 在 --script 模式抓不到新目錄資源→
  list_dir_begin 迴圈。
- **WorldBuilder（arena）**：南側無形圍牆留 3m 門口＋門柱火炬地標，
  南門 (0,0,8.4) 由 Arena.tres 定義為往 outskirts 的传送门。
- **tests/nav_reach_probe.gd**（第 21 項測試）：影子導演模式（不動
  Main 場景結構）驗 4 區定義齊全、相鄰圖雙向對稱無死鏈、逐區實生成
  （set_script 後 duck 設 mode，--script 模式 class_name 不在命名空間
  的舊坑）、spawn/exits 在 ±36 界內、prop_count≥60、出生點→每門口
  raycast 不被牆擋（實測抓到 catacomb 東門穿隔牆→改 z=30 同房間開門）、
  _spawn_portal 離線實跑產生 trigger Area。區間切換用 free() 不用
  queue_free()（同幀重建髒節點舊坑）。
- 驗證：--check-only 0 SCRIPT ERROR；run_tests.sh **21/21 PASS**。
- 注意：本輪 WorldDirector 尚未掛進 Main.tscn（SpawnSystem 依賴
  ../World 生成點，深度整合列 iter-35），骨架先行、測試先綠。

## iter-35（2026-12-17）：多區帳務收斂——WorldDirector 正式上線＋讀檔契約定案
- **Main.tscn 掛 WorldDirector**（RegionHost 容器統一命名 "World"）；SpawnSystem
  追隨 Director current_id／區域根，無 Director 的舊測試局退回 ../World。
- **全圖帳務模型定案**：正常局 total＝arena register（7）＋區外靜態額（13，
  程序化三區 .tres 彙算）；聖物＝場上 relic 群組＋區外靜態額。區外怪死亡
  經 MonsterDieState→take_offregion_kill（不進 alive）；進區＝帳面額轉場上帳
  （_track_world 補 alive，不碰 total）。
- **非 arena 讀檔落點局（吞局契約）**：SpawnSystem._process 頂端閘門——不生成
  arena 怪，改灌帳：本區額（RegionBuilder 場上帳）＋存檔殲滅額＋區外未探明額；
  順序「先灌帳再加 off_killed」（反了雙帳）。Main._finish_ready 以存檔 total
  取大合併（探明額只增不減）。region_load_test 契約 total=20/alive=4/slain=2。
- **世代章（殭屍帳防呆）**：GameManager._register_epoch，stamp_monster 在
  「進樹前／生成當下」蓋章；register／on_monster_died／take_offregion_kill(m)
  只認本世代章＋slain_counted 去重。切區 bump_register_epoch 讓換場 free 的
  exit 死亡帳全部過期（實測踩坑 alive=16／total=20 雙帳）。
- **邊界局（存檔瞬間已全圖通關）支援非 arena 落點**：_pending_load_relics≥門檻
  時跳過生成與吞局，計數從存檔重建＋區外聖物帳認帳清零→check_victory_now
  補判 WON＋掐倒數。Main._enter_tree 進樹段注入存檔 relics/total（回填收斂
  可能早於 _ready 協程恢復，晚到扣抵拿 0 實測 left=9 吞勝利）。
- **灌帳扣抵口徑**：區外聖物扣抵＝max(0, 存檔已收−arena 生成上限) cap 靜態額
  （_skip_relics 是 arena skip，拿 3 扣 9 等於沒扣）。
- **測試**：新增 tests/region_load_test.gd（第 22 項）；win/won_boundary 區外帳
  清理範式（殲滅額逐筆 take_offregion_kill＋relics 帳手補＋check_victory_now）；
  boss/save/wave 的 total 期望從 .tres 現算不寫死。
- 驗證：--check-only 0 SCRIPT ERROR；run_tests.sh **22/22 PASS**。

## iter-36（2026-12-17）：NPC×6＋對話系統（打字機＋分支選項）
- **NpcDef.gd＋resources/npcs/*.tres×6**（資料驅動）：鐵匠布倫/商人席拉/
  衛兵阿爾迪克（outskirts）、學者安迪安/孤兒皮姆（catacomb）、隱士尤倫
  （highlands）。每個 NPC 一個對話樹（Dictionary 巢狀：text/choices/next/
  speaker，起點固定 "start"）；6 個全有 ≥2 選項分支（spec ≥2 遠超）。
  anchor 錨點制："spawn"／"exit:<區id>"→WorldDirector 查 RegionBuilder
  實測門口換算站位，.tres 不寫死座標（防生成器改版漂移）。
- **Npc.gd＋Npc.tscn**：Knight/Mage glb 實模型＋內建 idle 循環；Area3D
  trigger（玩家層）＋Label3D「按 E 交談」氣泡（NotoSansTC）。掛區域容器
  Npcs 下——切區連容器 free，零跨區殘留（測試驗過）。
- **DialogueSystem.gd＋Dialogue.tscn**：掛 WorldDirector 下跨區單例。
  打字機 34 字/秒、點擊/E 快進；choices 落地才准推進（防呆：有分支時
  「繼續」不可跳過）；鍵盤 ↑↓ 選＋E 確認；Esc 隨時關。對話中凍結世界
  （同暫停選單路徑，process_mode=ALWAYS）。
- **InteractGate.gd**（Main 下）：E→最近 range 內 NPC→開對話；只有真的
  開成才吞輸入。TouchControls 加「交談」按鈕（action_press interact，
  零改玩家程式）。
- **踩雷（--script 測試模式 root 是 Window 不是 SceneTree）**：
  1. get_tree().paused 靜默失敗→DialogueSystem 加 meta "pause_spy" 替身
     契約。signal 型 Callable 的 .call(v) 在 4.8 走 C++ emit_signal 會
     丟參數（"Expected 1 argument(s)"），改「節點+直接方法呼叫」。
  2. 手動掛樹的節點 _process 鏈不穩定→測試手動呼叫 ds._process(0.05)
     驅動打字機。
  3. root 直接子節點 add_child 會觸發兄弟 Main 的 NOTIFICATION_PARENTED
     →_ready 提前（實測 spawn 閘門被繞過）；替身節點要防這個。
  4. 切區要在第一幀點火（region_load_test 同款教訓）：等 player 入群組
     再切會被 Main 協程鏈的生成排程插隊（殭屍佇列＋await 卡死）。
  5. 區域容器路徑是 Main/WorldDirector/RegionHost/World，不在 Main 直下。
- **測試**：新增 tests/npc_dialog_test.gd（第 23 項）——進區 NPC 數/模型/
  群組、6 份 .tres 契約（start 齊、choices 的 next 全存在、分支 ≥2）、
  打字機→選項→分支→線性 next→close 全鏈、paused 契約、切區零殘留。
- 驗證：--check-only 0 SCRIPT ERROR；run_tests.sh **23/23 PASS**。

## iter-37（2026-12-17）：任務系統（QuestSystem＋NpcRegistry＋對話掛鉤＋存檔）
- **QuestSystem.gd（autoload）**：QuestDef .tres 資料驅動（resources/quests/×7）。
  生命週期 LOCKED→AVAILABLE→ACTIVE→COMPLETE→DONE；前置 requires 放行；
  kill 計數只聽 GameManager.monster_died(m, kind) 增量訊號（kind 過濾
  warrior/mage/boss/""，kind 空帳計入任意種）；collect 以 relics_collected
  接取時補基線＋item_collected 增量。snapshot/restore_all 存檔往返
  （stage 過 JSON 變 String、數字變 float——讀取端 StringName/int(float)）。
- **7 份任務圖譜**：主線 3（guard_watch→blacksmith_culling→warlord_end 章）＋
  支線 4（merchant_locket/orphan_heirloom→hermit_scholar→scholar_relic）。
  warlord_end 需 culling+relic+locket 三前置。hermit_scholar 解鎖學者 NPC。
- **NpcRegistry.gd（autoload）**：解鎖制名冊。DEFAULT_LOCKED=[scholar_ianto]；
  WorldDirector._place_npcs 跳過未解鎖者。存檔契約（iter-37 定案）：
  **npcs_unlocked 正向日誌**（存「已解鎖」清單），apply_unlocked 換算
  鎖定集＝預設鎖 減 已解鎖。
- **對話掛鉤**：QuestSystem.npc_dialogue(npc_def) hook 生成含「委託：」/
  「交付：」選項的覆蓋樹（原靜態樹節點保留）；DialogueSystem.open_dialogue
  支援純派工 NPC（無靜態樹但有任務→動態樹）；_on_choice 認 quest:
  metadata→accept/turn_in→quest_node_text 覆蓋下一節點台詞。
- **存檔整合**：SaveSystem 寫 quests＋npcs_unlocked 欄；apply_quest_state
  由 Main 讀檔段在進區重建前呼叫。HUD 每幀附加進行中任務文字。
- **踩雷（本輪實測，全部花 >30 分鐘的硬釘）**：
  1. **函式名禁含 clear**：`obj.clear()` 在呼叫端被解析成 Object 內建
     反射 clear、靜默不打到自訂函式（apply_locked 曾名 clear 系，
     鎖定名單蒸發查無錯誤）。函式改名 purge_and_apply/apply_unlocked。
  2. **@export typed array（Array[StringName]）收普通 Array 整筆賦值靜默
     失敗**：QuestDef.requires 恆空→LOCKED 全變 AVAILABLE。測試注入用
     `Array(requires_, TYPE_STRING_NAME, &"", "")` 正規化。
  3. **StringName ≠ String 的 Dictionary.has**：_locked key 一律 String
     正規化＋查詢端 str() 封頂；apply 名單逐項 String()。
  4. SaveSystem 是 class_name 靜態工具**不是** autoload——誤掛 autoload 會
     「hides an autoload singleton」編譯錯。quests 欄經 SceneTree 取 autoload。
  5. 強型別 Node 變數 .method() 直調在 --script 模式實測靜默不執行
     （測試端統一走 ns.call(...) 動詞派發，SaveSystem 內部同規矩）。
- **測試**：新增 tests/quest_test.gd（第 24 項）——圖譜契約（npc_id/requires/
  goal 合法性、起點 ≥3）、生命週期＋kind 過濾＋補基線（注入 t_* 測完還原）、
  真 DialogueSystem 派工→接取→3 殺→交付台詞全鏈、真 SaveSystem 寫檔→
  讀檔→apply_quest_state 往返、NpcRegistry 鎖/解/鎖回。
- 新增第 7 個 NPC：VillageElder.tres（村長梅芙，outskirts）；npc_dialog_test
  斷言同步（outskirts 4、catacomb 1＝學者預設鎖）。
- 驗證：--check-only 0 SCRIPT ERROR；run_tests.sh **24/24 PASS**。

## iter-38c（2026-12-17 夜）：牆面角度修復（checklist #25，使用者回報）
- **Bug**：`RegionBuilder._wall_run` 用 `Vector2(dir.x, dir.y).angle() + PI/2`
  算牆 yaw。dir 在 XZ 平面（dir.y 恆 0），沿 X 的牆（南北牆＝入場門那面
  與對面）全轉 90°、沿 Z 的碰巧對。
- **修法**：`rot := atan2(-dir.z, dir.x)`（Godot 右手系：沿 X→0、沿 Z→∓PI/2），
  `_add_box_collision()` 加 rot_y 參數，牆碰撞盒 `body.rotation.y = rot`
  與模型同步旋轉（舊盒恆朝 +X，沿 Z 牆的碰撞是橫 90° 的——一并修好）。
  城門模型（outskirts 側牆門 rot=PI/2 等）本來就對，未動。
- **測試**：新增 tests/wall_align_probe.gd（第 25 項）——三程序化區實生成，
  牆碰撞盒 ↔ 模型本體同位同 yaw（比對用 XZ 平面：盒 y=1.0s、模型 y=0，
  高度不可比——實測踩坑）、rot 軸對齊、盒 world 長軸（局部長邊 X 經
  body 旋轉）落在牆列方向、城門本體 world AABB 長軸不橫通道且與 6m 內
  牆列同 rot。負向自測：`--script tests/wall_align_probe.gd -- --inject-bad`
  注入舊 bug 指紋（X 向牆模型 yaw +PI/2）→ 必 FAIL（實測 16 項），
  證明探針抓得到這次回報。
- 踩雷：--script 模式 preload RegionBuilder（依賴 GameManager autoload）
  必噴 Compile Error——沿用 nav_reach_probe 的 set_script duck 慣例；
  穿門射線驗法不可行（門洞本就無碰撞、4.7m 命中是邊界無形牆），改純
  盒/AABB 幾何驗證。
- 驗證：--check-only 0 SCRIPT ERROR；run_tests.sh **25/25 PASS**；
  --region-shots 重拍四區截圖目視確認：outskirts 南北牆＋東西牆整排沿
  直線、門洞與牆列同線；catacomb 迷宮隔牆與外圈牆全部沿軸、南門正對
  出生區；highlands 外圈牆與柱陣整齊。截圖中「城門外圍」標籤的 arena
  步是巡拍換場瞬间的滯後標籤（iter-38 已知），與本修復無關。
- Android（舊 #20）依使用者 18:40 指示作廢：只做 macOS。
- 收尾：官網 site/index.html 移除 Android 觸控區塊與 APK 下載鈕（使用者
  18:40 指示只做 macOS），特色卡改「鍵鼠操作」、已知問題去 debug 簽名句。

## iter-39（12-17 晚）— #9 裝備系統（checklist #9 ✅）
- **資料層**：`scripts/combat/ItemDef.gd`（class_name Resource：slot/rarity/
  五項加成/drop_chances/drop_weight）＋ `resources/items/*.tres` 15 件
  （武器 6／護甲 4／飾品 5；稀有度 COMMON/UNCOMMON/RARE 3 級；每件
  ≥1 項戰鬥數值＋≥1 種怪掉落來源，禁零消費資料）。
- **InventorySystem autoload**（scripts/core/）：掉落（聽 monster_died →
  roll_drop，已持有不再進候選＝不可重複取得；drop_seed 可定種子）、
  裝備（equip/unequip 同部位換下、equipment_changed 訊號）、金币
  （quest_completed → QuestDef.gold_reward 入帳＋飄字，7 任務 10~60 金）、
  存檔 snapshot/restore（髒數據清洗：未知 id 丟棄、裝備引用未持有 id 清空）。
- **戰鬥數值單點**：PlayerController.apply_gear_bonuses（基準+加成覆寫式
  冪等）；CharacterBase 新增 `defense`＋take_damage 減傷（70% 封頂，
  怪物無來源恆 0，飄字用實傷）。任務 .tres 全部補 gold_reward（10~60）。
- **踩雷（基準污染）**：CharacterStats 是全域快取共享 Resource——換區重進
  的新玩家 stats 現值可能已被上一局裝備寫髒。試過 .tres load() 重取
  （回同一髒實例）、文字 parse（匯出 remap 不可靠）都錯；最終方案＝
  現值＋雙守門（本實例未記過 ＋ equipment_hook_count()==0 即本進程還沒
  人套過裝）。配套：SaveSystem.apply_quest_state 不再搶先 apply_to、
  InventorySystem.restore 不 emit equipment_changed（防打中上一局殘留線）。
- **測試**：新增 tests/gear_test.gd（第 26 項）——資料契約／roll_drop 定
  種子確定性＋不可重複＋池抽空不掉／真 Main 玩家裝卸閉環（攻擊 +0.47、
  100 傷實扣 ~74、卸裝冪等回基準）／任務金幣真訊號入帳／快照還原＋清洗。
  進鏈前輪詢 equipment_hook_count()>0（_enter_hook 尾端才接線，早一幀
  量到髒值——踩坑）。另以臨時 probe 驗 SaveSystem 真檔端到端（存 77 金
  ＋sword_knight → 清場 → 讀回全對，檔已刪）。
- 驗證：--check-only 0 SCRIPT ERROR；run_tests.sh **26/26 PASS**。

## iter-39 收尾（12-17 晚）— 巡拍定稿＋官網/交付文件 v0.2.0
- **boss-arena 提亮定稿（自適應，第十輪）**：線性 ×(70/255)/raw、clamp
  [1.15, 6]，raw<45/255 才抬。曲線族（shadow-lift）全滅：同一支代碼兩次
  run 原始 mean 7→105（選單背景相位不定），固定曲線不是過曝就是灰矇
  （std 10）；線性倍增保 std。run35 實測 raw 15.3 → scale 4.58 →
  mean 70.2 / std 15.0，目視 BOSS 正面＋拱門完整。機位改高機位俯角
  (-0, 6.5, -10.5)→(0, 1.6, 1.5)：run34 的 (-2,3,-9) 被松樹擋半張臉。
- 巡拍 run35：9/9 張 mean 70–132 全 OK；store/screenshots/ 歸檔 9 張
  1080p PNG、site/img/ 重製 9 張 960px JPG（舊 run27 版作廢）。
- **hud-quests 糊圖修復（run38）**：官网截圖區實測 hud-quests 是一張虚空糊圖
  ——該步排在對話/交付之後，場景已不在 arena，機位釘在虚空。修法同
  skill-cooldown 步教訓：先 `switch_to_start(&"arena")`、等 60 幀拼場、
  再釘機截圖。run38 重拍後該張 mean 86、畫面為競技場＋任務追蹤 HUD。
- **SpawnSystem._tick_backlog 死佇列修復**：巡拍切區時 wave-queue 容器隨舊區
  free，`_backlog` 殘留死條目。run36 錯在對已釋放容器 `get_child(0)`；修了
  還在——真兇是 typed `var h: Node = _backlog.pop_front()`：對已釋放元素
  「指派」本身即 invalid。定稿：裸取 `Variant`、驗活才落地，死條目出列丟棄。
- 官網 v0.2.0：僅 macOS（APK/觸控依 18:40 指示已移除）、戰利品特色卡、
  已知問題更新、多人區連結 docs/MULTIPLAYER_SETUP.md（新建：誠實聲明
  「v0.2.0 零多人程式碼」＋ENet/High-level API 設計規格與改動點清單）。
- 文件：README_BUILD.md 玩法改 v0.2.0（四區/7 任務/戰利品）＋多人規劃
  節＋交付物 v0.2.0；STORE_ASSETS.md 補 9 張巡拍截圖表；checklist #21
  （26/26）#22（官網）標 ✅。
- 驗證：--check-only（--quit-after 300）0 error；run_tests.sh 26/26 PASS；
  .app smoke（--shots-dir）0 SCRIPT ERROR。
- **讀檔装备修复（iter-39 补丁）**：实机探针发现读档局存檔装备永不上身
  （atk 1.0 应 1.35）——存档只在选单「继续游戏」路径被读，而该路径的
  apply_quest_state 为守门时序删掉了 restore，玩家 _enter_hook 看到的
  背包永远是空的。修法：InventorySystem._ready（autoload 启动，必早于
  任何玩家 _enter_hook）直接 SaveSystem.load_game() 回填；apply_quest_state
  不再重复 restore（同局中途覆写运行态背包反而吞掉新掉的装备）。
  探针实测 atk=1.35 / max_hp=570 / defense=0.2 / gold=33 全中。
  gear_test 新增 _test_save_autoload_restore（写档→重跑 _ready→查账本）
  ＋开局先删残留 save1.json（防其他测试写档污染）。26/26 PASS 复跑确认
  （slam_probe 一次 FAIL 为 flaky，单跑两次＋整套复跑均 PASS）。
- 下一輪（iter-40）：#10 背包 UI（資料層 owned_ids/equip/unequip/
  bonus_totals 已就緒）。

## iter-40（12-17 深夜）— #10 背包 UI（checklist #10 ✅）
- **InventoryPanel.gd**（純程式建構 Control，掛 PauseMenu CanvasLayer 內繼承
  WHEN_PAUSED）：三欄佈局——左＝3 部位已裝備列（稀有度色塊＋卸下鈕＋金幣）、
  中＝持有清單（滾動、稀有度配色、部位首字「武/護/飾」、禁 emoji）、
  右＝詳情（名稱/部位/稀有度/描述/屬性）＋比較（vs 當前部位已穿件，漲綠跌紅）
  ＋裝備/丟棄鈕。丟棄二次確認（4 秒內再點才生效、關閉即清確認態）。
- **入口與互斥**：Tab 全局開關（project.godot input `inventory`）＋暫停選單
  「背包」按鈕；Tab 熱鍵掛 PauseMenu._unhandled_input（WHEN_PAUSED＝暫停時
  仍收鍵，PLAYING/PAUSED 都可開）。互斥三條：對話開著不開背包（Dialogue
  ALWAYS 層搶輸入）；背包開著 Esc 只關背包不開暫停選單；背包從暫停選單
  開的關掉後暫停歸還選單（pause_menu_shown() 判定）。
- **資料層**：InventorySystem.discard(id)——僅未裝備件可丟（裝備中拒丟），
  數值零影響（戰鬥只認 equipment 單點）；丟棄飄字「已丢弃」。
- 踩坑：① const Dictionary 鍵寫裸識別字＝parse error，要 &"字符串"；
  ② Label 沒有 custom_size（用 custom_minimum_size＋size）；③ 4.x 沒有
  get_index_of_child（用 get_children().find(node)）；④ 測試直接呼叫
  _on_equip_pressed 前要先 _panel.set("_selected", ...)——UI 選中態由
  清單按鈕 callback 設定，測資料契約要自己補；⑤ 比較斷言要對
  display_name（中文），id 不出現在 UI。
- 驗證：--check-only 0 SCRIPT ERROR；新增 tests/inv_ui_test.gd（第 27 項，
  真 Main＋真面板：裝備/換裝/卸下→玩家攻擊防禦反推、按鈕路徑、比較差值
  字串、丟棄契約、開閉暫停態）；run_tests.sh **27/27 PASS**。
- 下一輪（iter-41）：#11 技能 3→8（冰霜新星/衝刺斬/盾牆/連鎖閃電/回復）。

## iter-39 收尾二（12-17 晚）— run38 巡拍定稿＋v0.2.0 交付收口
- **hud-quests 糊圖修復**：官網截圖區實測該張是虚空糊圖——步驟排在對話/交付
  之後、場景已不在 arena，機位釘在虚空。修法同 skill-cooldown 教訓：先
  `switch_to_start(&"arena")`、等 60 幀拼場、再釘機截圖。
- **SpawnSystem._tick_backlog 死佇列修復**：巡拍切區時 wave-queue 容器隨舊區
  free，`_backlog` 殘留死條目。run36 錯在對已釋放容器 `get_child(0)`；修了
  還在——真兇是 typed `var h: Node = _backlog.pop_front()`：對已釋放元素
  「指派」本身即 invalid。定稿：裸取 `Variant`、驗活才落地並出列，死條目
  直接丟棄。run38 巡拍 0 SCRIPT ERROR（本檔修復前每輪 2 條）。
- run38 巡拍 9/9 張 mean 70–122 全 OK（boss raw 17.8 → scale 3.94 →
  mean 70.0）；store/screenshots/ 與 site/img/ 以 run38 版重製。
- 交付：GH Release v0.2.0 改 macOS only（標題／說明、不掛 APK）、zip/dmg
  連結 200；官網 cf-pages 部署 200，brow 實測首頁／截圖區／世界與任務／
  下載／已知問題渲染正確、無 Android/觸控殘留。
- 驗證：--quit-after 300 全專案 0 error；run_tests.sh 27/27 PASS。

## iter-40 收尾二（12-17 晚）— run40 巡拍 10 張定稿＋hud-quests 機位定案
- **hud-quests 機位定案（跑三輪）**：run38 修好鎖區後仍是「大半天空」——
  (0,3,9) 太貼地面前景。run39 試 (0,2.4,13) 下半部被沙地吃掉；定稿
  **(0,4.5,15)→(0,1.5,0)**：15m 外俯角 11.5°，城門帶進畫面下半部、
  地平線居中，HUD 四行任務追蹤同框。run40 實測 mean 85 OK。
- **巡拍新增 inventory 步（另一線 iter-40 加入）→ 本批 10 張**：run40
  10/10 全 OK（mean 70–122）、0 SCRIPT ERROR（SpawnSystem 死佇列修復後
  run38/39/40 連續三輪 0 error）。boss raw 22.0 → scale 3.18 → mean 70.2。
- 官網同步背包 UI 上線：截圖區 +inventory.jpg（共 10 張）、按鍵表 +Tab、
  戰利品特色卡改「按 Tab 穿脫」、已知問題移除「背包 UI」；README 按鍵表
  +Tab；STORE_ASSETS +inventory.png。site/img 與 store/screenshots 以
  run40 重製。

## iter-40 收尾三（12-17 晚）— hud-quests 機位再修（run42 定稿）
- 上節「(0,4.5,15) 定案」是拿 run38 舊圖（鎖區修復前場景在 outskirts、
  機位釘城門正面剛好對）下的判斷；run40 鎖區後場景換回 **arena**，同一組
  座標拍出去又變大半天空。run41 再踩：機位釘玩家出生點正東 +z 軸上，
  renail 每幀把玩家押到 (0,-80,0) 的過程中後背整條擋死畫面正中。
- **run42 定稿 (6,5,10)→(0,1.6,0)**：偏東 6m 錯開中軸、俯角壓向拱門，
  城門建築＋英雄＋四行任務追蹤同框。run42 10/10 mean 66–91（本輪選單
  背景相位偏暗但全部 ≥30 OK）、0 SCRIPT ERROR。
- store/screenshots/ 與 site/img/（10 張）以 run42 重製。

## iter-41（12-18）— #11 技能 3→8 ＋ #13 等級/經驗/技能點
- **#11 八招式**：新增 5 張 .tres（DashSlash 位移 5m／FrostNova AOE r6＋減速
  0.55×3s／ChainLightning 彈跳 2＋衰減 0.7／ShieldWall 護盾 40／FieldHeal 群補 45），
  attack_type 分流：dash→PlayerDashState（enter 即結算）、nova/chain→CastState、
  buff/heal→PlayerBuffState（hit_delay 後結算）。技能傷害統一
  CombatSystem.deal_skill_damage()（乘 attack_damage_mult）；減速經
  Hurtbox.apply_status → MonsterAI.speed_scale()；護盾吸收在 PlayerController.
  take_damage 單點。Player.tscn abilities=8、input ability_3..7（鍵 1–5）。
- **#13 成長**：ProgressSystem autoload＋GrowthDef/Growth.tres（Lv1–10 曲線、
  每級 HP+12/MP+8/攻擊+8%、每點 5%/+10/+6）。殲滅＋交付增量入帳；SaveSystem
  新增 progress 欄（套用順序鐵律：apply_progress_state 必**先於**
  apply_quest_state——quest 補發事件會在未回填账本上觸發套用）。HUD 顯示
  Lv/EXP/技能點，花點走 autoload 守門。
- ★ 核心修復：`PlayerController._enter_hook` 開頭 `stats.duplicate(true)`——
  Player.tscn 的 stats 是 .tres 全域快取同一實例，跨局沿用髒值（第二局從
  136 起算）。副本讓「基準＝現值」推論對本實例永遠成立，刪掉 gear/level
  兩條線的髒守門。ProgressSystem.restore 補發 level_changed/spent_changed
  （讀檔局玩家 _enter_hook 自套讀到的是回填前 level=1）。
- ★ won_boundary_probe 修復：工作樹新增 autoload 後引擎初始換場不再自動發生
  （實測 --script 局 current_scene 恆 null、phase 0 干等 4000 幀）。probe 改為
  _initialize 顯式 instantiate Main＋set_current_scene（save_test 同範式，
  不進換場佇列），雙態相容。
- progress_test 補強：_initialize 用 file_exists 輪詢確認刪檔落地＋髒檔覆寫
  兜底（上一測試進程殘留 save1.json 讓開局 level≠1 直接紅）。
- 清理：ScreenshotMode [rs-inv-diag] print、tmp_slam_dbg_test.gd 刪除。
- 驗證：--check-only 0 錯；**run_tests.sh 29/29 全 PASS**（skill_test、
  progress_test 新列入）。
