class_name RegionDef
extends Resource
## 區域定義（資料驅動，MISSION 鐵律：數值與內容來源在 resources/）。
## 每個可進入區域一個 .tres：場景、出生點、相鄰區域與各自入口。
## WorldDirector 依此表建後備圖（未模組化的區自動生成，不崩潰）
## 與傳送門；nav_reach_probe 依此表驗證連通與可達性。

## 內部 id（存檔與導航用）：arena / outskirts / catacomb / highlands
@export var id: StringName = &""
@export var display_name: String = ""
## 區內出生/抵達點（本區局部座標，y=地面）
@export var spawn_point: Vector3 = Vector3.ZERO
## 相鄰區域：key=相鄰區 id（StringName）、value=本區側入口位置。
## 用 Array 成對存（Resource 不支援 Map export）：
## portals_a=相鄰 id 清單、portals_b=本區入口位置清單（同索引對齊）
@export var neighbor_ids: Array[StringName] = []
@export var portal_positions: Array[Vector3] = []
## 本區是否已模組化（有專製 .tscn）。false → WorldDirector 用 RegionBuilder
## 程序化生成（mode = id）
@export var built: bool = false
## built=true 時的場景路徑（如 res://scenes/world/World.tscn）
@export var scene_path: String = ""
