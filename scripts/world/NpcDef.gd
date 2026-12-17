class_name NpcDef
extends Resource
## NPC 定義（資料驅動，MISSION 鐵律：內容來源在 resources/）。
## 一個 NPC 一個 .tres：所屬區域、站位、模型、對話樹。
## WorldDirector 進區時依 npc_ids 注入佈點；對話樹由 DialogueSystem 解讀。
##
## 對話樹契約（Dictionary 巢狀，.tres 可序列化）：
## - 節點 id（String）→ {
##     "text": 打字機文字,
##     "speaker": 顯示名（省略＝用 NPC 本名）,
##     "choices": [ { "text": 選項文字, "next": 節點 id }, ... ]  # 省略＝線性
##     "next": 下一節點 id（無 choices 時用；省略＝結束對話）,
##   }
## - 起始節點固定為 "start"。
## - 分支（choices ≥2）至少一處：spec 要求「≥2 處選項分支」由多份 .tres 合計。

## 內部 id（任務/存檔引用用），如 "blacksmith_bren"
@export var id: StringName = &""
@export var display_name: String = ""
## 所在區域 id（arena / outskirts / catacomb / highlands）
@export var region: StringName = &""
## 站位錨點（區內）："spawn"＝區出生點旁 4m；"exit:<id>"＝通往該區門口旁
## 4m（面向門口）；查不到錨點時退回預設站位 pos
@export var anchor: StringName = &"spawn"
## 站位錨找不到時的退回座標（y=地面）
@export var pos: Vector3 = Vector3.ZERO
## 進區時面向（弧度，繞 Y）。0=面向 -Z
@export var facing: float = 0.0
## 模型：KNIGHT／MAGE（AssetLibrary 常數鍵，NPC 腳本查表實例化）
@export var model: StringName = &"KNIGHT"
## 對話樹（見頂部契約）
@export var dialogue := {}
