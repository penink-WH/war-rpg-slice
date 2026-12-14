# iter-8：三招式資料驅動補齊（Dodge.tres）＋BGM 循環點依 sample 精算＋交付文件（2026-12-15）

## 目標
1. MISSION 要求「3 招式各有冷卻」——閃避此前只有狀態機、無冷卻/耗藍/資料檔，補齊成第三個 `AbilityData`。
2. 待辦「BGM 循環點改依 sample 精算」。
3. 交付項 README_BUILD.md 與 store 素材清單缺失，補上。

## 完成項目

### 1. 閃避招式資料化
- 新增 `resources/abilities/Dodge.tres`：id=dodge、attack_type=&"dodge"、mana_cost=10、cooldown=1.6、range_m=3.2（DIST）、anim=Dodge_Forward。
- `PlayerController.try_cast()`：dodge 型走專用分支——扣魔、進冷卻、`machine.transition(&"Dodge")`，不進 Attack/Cast 狀態。
- `_unhandled_input` 的 dodge 鍵改走 `try_cast(abilities[2])` 統一入口（冷卻中不放無敵滾）。
- `Player.tscn` abilities 掛上第三個資源；`HUD.tscn`/`HUD.gd` 加 `DodgeCd` 標籤（「空白鍵 閃避」＋倒數）。
- 新增 `tests/ability_test.gd`：abilities==3、dodge 資料驅動（cd/mana>0）、try_cast 後扣魔 80→70、冷卻 1.6 生效、冷卻中 can_use=false、狀態機進 Dodge → **ABILTEST PASS**。

### 2. BGM 循環點精算
- 實測 `battle_field.wav`（1058400 frames @44.1kHz）為 3 秒樂句循環：逐週期逐 sample 比對，週期 1 與 base 最大差 0（精確重複）；舊程式把整檔尾（23.7 秒）設 loop_end，等於在小節中段硬切。
- 修法：**執行期**於 `Main.load_bgm()` 統一蓋 `LOOP_FORWARD / 0..132300`（3s×44100）。
  - 關鍵雷：`.import` 的 `edit/loop_*` 只影響匯出後的 .sample，editor 執行期走源頭 WAV（loop 全 0）——只改 import 檔等於沒改。import 檔也同步設 2/0/132300 保持兩邊一致。
- 新增 `tests/bgm_loop_test.gd` 驗證 loop 參數 → **BGMTEST PASS (frames=214168 loop=0..132300)**。
  - 註：frames=214168 是 compress/mode=2（ogg 壓縮 import）後的 data 長度，132300 在其內合法。

### 3. 截圖模式防結算面板殘留
- 截圖前清場（iter-6）會連帶觸發 `_check_victory()`（怪全 0 時）→ ResultPanel 蓋住截圖。修法：清場後把 `GameManager.state` 搬回 PLAYING 並隱藏 %ResultPanel。實測四張截圖無面板殘留。

### 4. 交付文件
- `README_BUILD.md`：環境/建置/執行/按鍵表/玩法/五支 headless 測試/截圖模式/已知問題。
- `STORE_ASSETS.md`：Steam 文案草稿＋素材規格清單＋上架前置。
- `export_presets.cfg`：補 short_version/version=0.1.0、copyright（MISSION「版本號」交付項）。實測匯出物 `plutil` 讀到 CFBundleShortVersionString=0.1.0、`lipo -archs` = arm64 x86_64、adhoc codesign OK。

### 5. 規則掃描
- 全專案（.gd/.tscn/.tres/.cfg/.godot）emoji 掃描：0。logs/*.md 的 ✅ 計數符一併清除（MISSION 禁止事項零容忍延伸到文件）。

## 驗證鏈（全過）
1. `--import` 乾淨
2. `--quit-after 300` 真跑：0 SCRIPT ERROR
3. smoke PASS（632 tiles / 89 props / 6 monsters / 3 relics）
4. save_test PASS（roundtrip 4/2/55/6）
5. audio_test PASS
6. bgm_loop_test PASS（新）
7. ability_test PASS（新）
8. save→audio 交叉順序跑 PASS（無 order 相依污染）
9. macOS export 78MB → unzip 驗證 universal＋版本號＋adhoc 簽名
10. 截圖四張（logs/shots-iter8/）視覺模型逐張檢查：全繁中、無 emoji、無破圖、招式列三行完整不重疊、無結算面板殘留、模型皆貼圖非純幾何

## 下輪待辦
- 玩法深度：BOSS 或波次壓力（垂直切片完整度）。
- 天空頂部偏灰白，可再加深 sky_top_color。（舊）
- store 素材實際產出（膠囊圖合成、1080p 截圖挑選、宣傳片）。
- `resources/items/`、`resources/quests/` 空目錄尚未承載實際資料（任務目前硬編在 HUD/GameManager 常量，可資料驅動化）。
