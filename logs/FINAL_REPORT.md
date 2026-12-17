# FINAL REPORT — 聖戰遺蹟 War RPG Slice（v0.2.0，2026-12-17）

## 一句話總結
Godot 4.8 奇幻中世紀魔法戰爭 3D RPG 垂直切片 v0.2.0：四區連通世界、
7 任務、7 NPC 對話、戰利品掉落與裝備加成、存檔往返，26/26 headless
測試全綠，macOS 封裝上架 GitHub Releases v0.2.0，官網部署 Cloudflare
Pages。（v0.1.0 單區競技場切片報告的迭代全史在 logs/progress.md。）

## 交付清單
| 項目 | 狀態 | 位置 |
|---|---|---|
| 可執行遊戲（macOS） | ✅ | GitHub Releases v0.2.0：WarRPGSlice.dmg（106 MB）／WarRPG.zip（104 MB） |
| 官方網站 | ✅ | https://war-rpg-slice.pages.dev （原始碼 `site/`，9 張巡拍截圖） |
| 原始碼倉庫 | ✅ | https://github.com/penink-WH/war-rpg-slice （main） |
| Steam 商店素材 | ✅ | `store/`（capsule 三式＋背景＋4 張 v0.1 截圖）＋`store/screenshots/`（v0.2.0 巡拍 9 張 1080p），清單 `STORE_ASSETS.md` |
| 建置說明 | ✅ | `README_BUILD.md`（含多人規劃節） |
| 多人設計文件 | ✅ | `docs/MULTIPLAYER_SETUP.md`（誠實聲明：v0.2.0 未實作，純設計規格） |
| 素材授權 | ✅ | `CREDITS_LICENSES.md`（全 CC0／OFL，原文隨附 `assets/licenses/`） |
| 達標清單 | ✅ | `logs/RPG_SPEC_CHECKLIST.md`（25 項逐項證據） |
| 迭代日誌 | ✅ | `logs/progress.md`（iter-1 ～ iter-39） |
| Android APK | ❌ 作廢 | 使用者 12-17 18:40 指示：Android 版人物全黑、放棄——僅交付 macOS |

## 遊戲內容（v0.2.0 垂直切片範圍）
- **四區世界**：聖淵競技場、城門外圍、地下墓穴、祭壇高地（程序化 72×72m），
  城門與傳送門連通，切區帳務與讀檔落區正確
- **任務**：7 個（主線 3＋支線 4），HUD 追蹤、對話接取／交付、金幣獎勵、存檔往返
- **NPC**：7 位（鐵匠/商人/衛兵/村長/學者/孤兒/隱士），打字機對話＋選項分支
- **戰鬥**：斬擊／火球／無敵翻滾；骷髏戰士、骷髏法師、骷髏王 BOSS
  （衝鋒／怒吼／召喚／狂暴）
- **戰利品**：15 件（武器 6／護甲 4／飾品 5、3 稀有度）分池掉落、
  不可重複取得，攻擊／防禦／魔力即時生效並隨存檔保存（背包 UI 在下一版）
- **系統**：主選單、暫停選單、存檔／讀檔、設定持久化、勝負結算

## 未包含（誠實清單）
背包操作 UI、金幣商店、等級成長、第 4 個以上技能、更多敵人種類與
第二名 BOSS、小地圖、個人介面、**多人連線（零程式碼，僅設計文件）**。
逐項現況見 `logs/RPG_SPEC_CHECKLIST.md`。

## 技術架構（MISSION.md 鐵律全遵守）
- 分層：scenes 組裝／scripts 行為／resources（.tres 唯一數值來源）
- 角色動作一律 StateMachine；零 emoji；零無紋理純幾何；素材全有授權
- 驗證鏈：`--check-only` 0 SCRIPT ERROR＋`tools/run_tests.sh` 26/26 PASS
  （新增 gear_test 裝備閉環、wall_align_probe 牆面幾何＋負向自測）
- 截圖模式（`ScreenshotMode.gd` autoload）：`--shots-dir`、`--region-shots`
  四區巡拍一輪 9 張、`--slam-shot`／`--dodge-shot` 等開關

## 踩雷與教訓（v0.2 期選錄，全錄於 logs/progress.md）
- **boss-arena 提亮折損十輪**：同一支代碼兩次 run 的原始亮度 mean 會從
  7 跳到 105（選單背景相位不定）→ 任何固定係數／曲線必然過曝或灰矇。
  定稿＝先量原始均值再**線性** ×(目標/raw)：線性保 std（對比），
  shadow-lift 曲線把暗部擠成同一灰階（std 10 的灰霧景）。
- `Environment` 無 `diffuse_light_energy`/`specular_light_energy`（4.8）；
  typed `Array[AbilityData]` 經 `get()` 回 Nil——兩類每幀 SCRIPT ERROR
  會打死截圖 pump 存檔路徑。
- CharacterStats 是全域快取共享 Resource：装备寫髒現值污染下一局——
  加成套用以「本實例未記過＋程序內沒套過裝」雙守門。
- 牆面 rot 用 `atan2(-dir.z, dir.x)`（沿牆不轉 90°），碰撞盒同步旋轉。
- 截圖機位先確認遮擋物（松樹擋 BOSS 臉）與朝向（ModelHost rotation.y=PI
  才是面朝相機）。

## 後續建議（正式版）
- iter-40 起按 checklist 依序補：背包 UI → 技能 → 敵人 → 成長 → 經濟 →
  小地圖 → UI 補齊 → 多人（先區網後房間碼，見 docs/MULTIPLAYER_SETUP.md）
- Steamworks 入組＋商店頁審核（素材已備，見 STORE_ASSETS.md）
- Apple Developer 公證（消 Gatekeeper 提示）
- 宣傳片（WeftCut 錄遊戲剪輯，規格欄位已留）
