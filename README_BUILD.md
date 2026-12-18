# War RPG Slice — 聖戰遺蹟（建置與執行說明）

奇幻中世紀魔法戰爭 3D RPG 垂直切片。Godot 4.8（GDScript）、macOS universal build。

## 環境需求
- Godot 4.8（僅開發/匯出需要；一般玩家直接跑匯出好的 .app）
- macOS 11+（arm64）或 10.12+（x86_64）

## 建置（macOS，未簽名可執行交付）
```bash
# 1. 匯入資產（首次或資產變動後）
godot --headless --path . --import

# 2. 正式匯出（輸出 build/macos/WarRPG.zip，內含 War RPG Slice.app）
godot --headless --path . --export-release "macOS" build/macos/WarRPG.zip
```
zip 解壓即得 `War RPG Slice.app`（adhoc 簽名、arm64+x86_64 universal）。
首次開啟若被 Gatekeeper 擋：右鍵 → 開啟（未公證屬預期，見 MISSION 交付定義）。

## 執行
```bash
unzip build/macos/WarRPG.zip -d ~/Games
open "~/Games/War RPG Slice.app"
```

## 按鍵
| 動作 | 按鍵 |
|---|---|
| 移動 | W A S D（相對相機） |
| 奔跑 | Shift |
| 視角 | 滑鼠 |
| 斬擊（近戰） | 滑鼠左鍵 |
| 火球（法術） | E |
| 閃避翻滾（無敵，耗魔力） | 空白鍵 |
| 疾影斬（位移） | 1 |
| 冰霜新星（範圍） | 2 |
| 連鎖閃電 | 3 |
| 盾牆（護盾） | 4 |
| 聖光術（治療） | 5 |
| 互動／對話（NPC） | F |
| 背包（穿脫／比較／丟棄） | Tab |
| 暫停選單（存檔/設定） | Esc |
| 結算後重開 | R |

## 玩法（v0.2.0 垂直切片）
四個區域（聖淵競技場／城門外圍／地下墓穴／祭壇高地）以傳送門連通。
跟隨 HUD 任務追蹤推進主線（7 個任務：主線 3＋支線 4），與 7 位 NPC
按 F 對話（打字機＋選項分支），擊敗骷髏王完成「聖戰的終局」即勝利；
HP 歸零則失敗。擊敗怪物有機率掉落 15 件戰利品（武器／護甲／飾品、
3 稀有度），收入背包按 Tab 穿脫（數值比較／丟棄），強化攻擊／防禦／魔力
並隨存檔保存。
進度記錄：暫停選單可存檔／讀檔（含所在區域與任務進度），
音量/靈敏度在設置面板調整後持久化。

## 測試（headless，全部應印出 PASS）
```bash
godot --headless --path . --script tests/smoke_test.gd      # 世界組裝/生成
godot --headless --path . --script tests/save_test.gd       # 存檔→讀檔 roundtrip
godot --headless --path . --script tests/audio_test.gd      # 音訊 bus/設定滑條
godot --headless --path . --script tests/bgm_loop_test.gd   # BGM 循環點（132300 sample）
godot --headless --path . --script tests/ability_test.gd    # 三招式資料驅動閉環
godot --headless --path . --script tests/econ_probe.gd      # 魔力經濟（回魔收斂＋DPM 曲線）
godot --headless --path . --script tests/ft_probe.gd        # 傷害飄字（釘錨／配色／疊字）
```
注意：`--check-only` 在本專案會掛住不退出（Godot 4.8 實測），改跑
`godot --headless --path . --quit-after 300` 做全專案腳本載入檢查。
headless 下 `play()` 過的 WAV 退出必報 ObjectDB 洩漏——4.8 已知行為，以 PASS 字樣為準。

## 截圖模式（開發驗證）
```bash
godot --path . -- --shots-dir logs/shots            # 主選單＋遊戲三方位
godot --path . -- --shots-dir logs/shots --pause-shot
godot --path . -- --shots-dir logs/shots --settings-shot
```
自訂參數必須放在 `--` 之後才會進 `get_cmdline_user_args()`。

## 專案結構與分層
見 `MISSION.md`：scenes 組裝／scripts 行為／resources 數值（.tres 唯一數值來源）。
素材授權全錄於 `CREDITS_LICENSES.md`。

## 已知問題
- 未公證：其他機器首次開啟需右鍵開啟或 `xattr -dr com.apple.quarantine`。
- 音效為程序化合成（原型用），正式版可換商業音庫（授權同檔維護）。
- 怪物死亡屍體 2 秒後移除（垂直切片取捨，非物理屍體）。

## 多人連線（規劃中，尚未實作）

v0.2.0 為單機遊戲，沒有任何多人程式碼。未來的區網直連與 6 碼房間碼
設計規格見 `docs/MULTIPLAYER_SETUP.md`（設計文件，非功能說明）。

## 交付物（v0.2.2）
- 官網：https://war-rpg-slice.pages.dev （原始碼 `site/`，部署
  `~/.local/bin/cf-pages-deploy.sh site war-rpg-slice`）
- GitHub Releases v0.2.2：`WarRPGSlice.dmg`＋`WarRPG.zip`（macOS）
  https://github.com/penink-WH/war-rpg-slice/releases/tag/v0.2.2
- Steam 商店素材：`store/`（四張 1080p 截圖、capsule 616x353／460x215／
  374x448、背景 1438x810），合成器 `tools/make_capsules.py`，清單見
  `STORE_ASSETS.md`。乾淨截圖重拍：
  `godot --path . -- --hide-hud --clean-bg --shots-dir <dir>`
  （`--slam-shot`／`--dodge-shot` 可拍 BOSS 衝鋒與翻滾特寫）。
