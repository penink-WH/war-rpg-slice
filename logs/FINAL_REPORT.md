# FINAL REPORT — 聖戰遺蹟 War RPG Slice（v0.1.0，2026-12-17）

## 一句話總結
Godot 4.8 奇幻中世紀魔法戰爭 3D RPG 垂直切片完成：完整玩法迴圈、
20/20 headless 測試全綠、macOS 封裝上架 GitHub Releases v0.1.0、
官網部署 Cloudflare Pages、Steam 商店素材全數就緒。

## 交付清單
| 項目 | 狀態 | 位置 |
|---|---|---|
| 可執行遊戲（macOS universal） | ✅ | GitHub Releases v0.1.0：WarRPGSlice.dmg（102 MB）／WarRPG.zip（97 MB） |
| 官方網站 | ✅ | https://war-rpg-slice.pages.dev （原始碼 `site/`） |
| 原始碼倉庫 | ✅ | https://github.com/penink-WH/war-rpg-slice （main） |
| Steam 商店素材 | ✅ | `store/`：4 張 1920x1080 截圖＋capsule 616x353／460x215／374x448＋背景 1438x810，合成器 `tools/make_capsules.py`，清單 `STORE_ASSETS.md` |
| 建置說明 | ✅ | `README_BUILD.md` |
| 素材授權 | ✅ | `CREDITS_LICENSES.md`（全 CC0／OFL，原文隨附 `assets/licenses/`） |
| 迭代日誌 | ✅ | `logs/progress.md`（iter-1 ～ iter-31） |

## 遊戲內容（垂直切片範圍）
- 一張可漫遊的骷髏競技場戰場（KayKit Dungeon＋Fantasy Town 素材）
- 騎士三招式：近戰斬擊、火焰法術、無敵翻避（耗魔力）
- 敵方 AI：近戰骷髏群、遠程法師包夾、骷髏王 BOSS（衝鋒／怒吼／召喚）
- 勝負條件：拾回 3 件聖物＋殲滅＝勝利；HP 歸零＝失敗
- 系統：主選單、暫停選單、存檔／讀檔、設定（音量／靈敏度持久化）、結算畫面

## 技術架構（MISSION.md 鐵律全遵守）
- 分層：scenes 組裝／scripts 行為／resources（.tres 唯一數值來源）
- 角色動作一律 StateMachine；零 emoji；零無紋理純幾何；素材全有授權
- 驗證鏈：每輪 `--check-only` 0 SCRIPT ERROR＋`tools/run_tests.sh` 20/20 PASS
- 截圖模式（`ScreenshotMode.gd` autoload）：`--shots-dir`＋`--hide-hud`／
  `--clean-bg`／`--slam-shot`／`--dodge-shot` 等開關，可重現全部商店截圖

## 踩雷與教訓（選錄，全錄於 logs/progress.md）
- Godot 4.8：背景節流視窗內協程 await 永不復甦→截圖全改幀旗標接力；
  視窗 resize 釘不住（Godot 依螢幕蓋回）→存檔前 Image.resize 精準 1080p；
  headless 下 backbuffer 為 null→存檔前 null 防呆。
- CameraRig 每物理幀搶回相機→截圖窗口內關 rig 跟鏡＋逐幀釘機位。
- HUD 隱形必須逐幀釘在 _process 尾部（一次性隱藏被新場景／協程蓋回）。
- 場景清理只准動 Props 直接子節點；清理生效要隔幀（同幀不入 backbuffer）。

## 後續建議（正式版）
- Steamworks 入組＋商店頁審核（素材已備，見 STORE_ASSETS.md）
- Apple Developer 公證（消 Gatekeeper 提示）
- 多章節戰役、技能樹、更多魔物種族
- 宣傳片（WeftCut 錄遊戲剪輯，規格欄位已留）
