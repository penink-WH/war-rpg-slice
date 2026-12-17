# 多人連線設定文件（規劃中，尚未實作）

> **誠實聲明：v0.2.0 不含任何多人連線程式碼。**
> `scripts/` 下目前沒有任何 `MultiplayerPeer`／`ENetMultiplayerPeer` 的使用。
> 本文件是**未來版本的設計規格**，不是可用的功能說明。

## 目標

1. **區網直連**：同一 Wi-Fi 下，一人開房、一人輸入 `IP:Port` 加入（ENet）。
2. **6 碼房間碼**：透過一台輕量中介服務配對，双方各自與對方建立
   p2p 連線（打洞失敗時自動退回「連線失敗，請改用區網」）。
3. **最小同步範圍**（2 人 coop）：玩家位置／動畫狀態、敵人生成與
   血量、任務進度、掉落祕鑰。

## 採用技術（Godot 4.8 內建）

- `ENetMultiplayerPeer` + `MultiplayerAPI`（高層 RPC）。
- 場景樹同步：以 `MultiplayerSpawner` 同步敵與掉落，
  `MultiplayerSynchronizer` 同步玩家節點。
- 權威模型：host 為敵人 AI 與任務結算的權威端；客戶端只送輸入意圖。

## 預計改動點

| 模組 | 改動 |
|---|---|
| `scripts/main/Main.tscn` | 大廳選單（開房／加入／返鄉）；`WorldDirector` 的切區改由 host RPC 驅動 |
| `scripts/characters/PlayerController.gd` | 輸入→RPC；`MultiplayerSynchronizer` 掛節點；`faction` 仍為 player |
| `scripts/ai/MonsterAI.gd` | 只在 host 跑 `physics_process`；客戶端收動畫與位置同步 |
| `scripts/core/QuestSystem.gd` | 任務狀態變更由 host 廣播（RPC），存檔僅 host 落地 |
| `scripts/core/InventorySystem.gd` | 掉落由 host 決定並 RPC 派發；祕鑰不重複掉 |
| 新增 `scripts/net/Lobby.gd` | 房間碼中介協定（HTTP 或 UDP beacon 二選一，實作時定案） |

## 為什麼還沒做

垂直切片階段優先把單機核心循環（世界／任務／對話／戰鬥／存檔）
做到可玩可驗。多人需要同步模型與反作弊取捨，影響所有現有模組，
屬於下一階段的工程，不塞進 v0.2.0。

## 目前可玩內容

單機完整：4 區、7 任務、7 NPC、勝負結算與存檔。見官網
https://war-rpg-slice.pages.dev 與 README_BUILD.md。
