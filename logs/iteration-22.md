# iter-22：音效混音巡視＋佇列出場演出＋HUD 深處動靜提示（2026-12-15）

## 目標
上輪待辦三件全部落地：音效混音巡視（音量平衡＋閒置檔補場景）、佇列放行時的出場演出、HUD 分批出場氛圍提示。

## 混音巡視（實測數據先行）
對 `assets/audio/sfx/` 全部音效跑 RMS（dBFS）分析，找出「最弱」與「從沒被播過」兩類問題：

| 檔 | 原始 RMS | 處置 |
|---|---|---|
| sword_hit | −23.8（全庫最弱） | 玩家受擊播放音量 −8dB → **0dB**（受擊是最需要存在感的回饋） |
| boss_hit | 閒置（無任何呼叫點） | 補場景：玩家近戰命中 BOSS（PlayerAttackState）＋投射物命中 BOSS（Projectile）都疊播 boss_hit |
| fireball_whoosh | 閒置 | 補場景：火球發射後 0.12s 播 whoosh（−12dB），投射物有呼嘯感 |
| fireball_cast | 音量偏輕 | 法師出手（MonsterAI 施法分支）補 fireball_cast −8dB，遠處施法有聽覺預警 |
| monster_die | — | 復用為佇列出場低吼：pitch 0.75、−16dB（「深處有什麼醒了」） |

## 佇列出場演出（SpawnSystem._tick_backlog 放行分支）
- 低吼：`Sfx.play_at(&"monster_die", pos, -16.0, 0.75)`。
- 塵爆：複用 `SummonBurst.tscn` 在放行位置炸一小段塵。三個實測雷：
  1. 特效**掛場景層（get_parent()）不掛怪腳下**——容器 PROCESS_MODE_ALWAYS，掛 queue_free 排隊中的殭屍怪底下＝特效被拖著走（won_boundary 同款坑）。
  2. 特效 `visible=false` 進場，自己 `tree_entered` 時再現身（同理，進樹前不該出現）。
  3. `call_deferred` 進樹的特效，`OneShotFx._ready` 只 kick 當時已在場的粒子——必須在 `tree_entered` 手動補 kick `GPUParticles3D.emitting`，否則塵爆永遠不發射。

## HUD 深處動靜提示（WaveHintLabel）
- `scenes/ui/HUD.tscn` 任務列下方新增淡字 `WaveHintLabel`：佇列還有怪時顯示「骷髏深處還有動靜…（N）」，放行遞減、清空自動消失。
- **半生成過渡幀的計數不一致（本輪主要排錯）**：實測截圖抓到「剩 6＋佇列（1）」的矛盾幀。print 定位真兇：首批生成有 2 幀閘門＋call_deferred，`register_monster`（monsters_alive 累加）與 `_backlog.append` 分屬連續幀——HUD 每幀刷新，抓拍在半生成中途時 total 還沒到 7 但佇列已部分就緒。**修法：`_queued_enemies()` 加「首批已生成完毕」閘門（讀 SpawnSystem._spawned），未生成完一律回 0**——任務列與提示行在生成完成前都顯示穩定值，不會閃「（0）」也不會出現矛盾組合。

## 驗證鏈
1. import 0 ERROR。
2. **15 測全 PASS**（smoke/save/audio/bgm_loop/ability/boss/summon_fx/whoosh/roar/death/win/won_boundary/menu_orbit/hitstop/wave）。
3. 實跑非 headless `--shots-dir` exit 0、0 SCRIPT/SHADER ERROR；視覺模型逐張確認：全繁中、WaveHintLabel 實際顯示、無破圖無懸浮物。
4. macOS export `build/macos/WarRPGSlice.dmg` 0 error（92MB）。

## 關鍵雷（必讀）
- **跨腳本兩個獨立更新的計數（register 與佇列 append 分屬連續幀），HUD 每幀刷新必抓到過渡幀的矛盾組合**——任何「A 計數 − B 計數」式顯示，兩者必須出自同一原子時刻，或加「就緒閘門」讓过渡期顯示穩定值。
- **`call_deferred` 進樹的一次性特效（OneShotFx 系）必須自己 `tree_entered` 補 kick 粒子＋先 visible=false**，否則不發射或被殭屍宿主拖走。
- **混音巡視要先量 RMS 再動手**：全庫最弱的 sword_hit（−23.8dBFS）恰好掛在最需要回饋的玩家受擊上，純靠聽很容易漏。
- 測試排錯用 `print` 進正式檔跑截圖模式，比猜時序快一個數量級；定位後刪乾淨再進 commit。
