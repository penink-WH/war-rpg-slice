extends Node
## NPC 名冊（iter-37）：解鎖制名單。
##
## 需求：特定 NPC 隨任務進度解鎖。預設全部解鎖（RegionDef.npcs 佈點照舊）；
## DEFAULT_LOCKED 裡的 id 開局鎖住，QuestDef.unlock_npc_id 在任務交付時
## 解鎖——WorldDirector 佈點時跳過未解鎖者，下次進區生效。
##
## 資料來源仍是 resources/npcs/*.tres（佈點），本名冊只管「誰現在能在場上」，
## 零座標、零數值。開局鎖的名單必須在 .tres 之外維護（此處），
## 避免 NpcDef 加欄位造成六份資源檔同步改動。

signal npc_unlocked(npc_id: String)

const DEFAULT_LOCKED := [
	# 「墓園學者安迪安」：完成学者委託鏈第一環（scholar_relics）才現身
	"scholar_ianto",
]

var _locked := {}


func _ready() -> void:
	for id in DEFAULT_LOCKED:
		_locked[String(id)] = true


func is_unlocked(npc_id: String) -> bool:
	# ★ 型別壁腳：_locked 的 key 一律 String（_ready/apply_unlocked 都正規化），
	# 但本函式的 String 參數收到 StringName 實參時「不會」轉成 String
	# （實測：明明鎖了，is_unlocked 查不到）。顯式 str() 封頂
	return not _locked.has(str(npc_id))


func unlock(npc_id: String) -> void:
	if _locked.erase(str(npc_id)):
		npc_unlocked.emit(str(npc_id))


## 讀檔回填（iter-37 定案契約）：ids＝「已解鎖」名單（存檔欄 npcs_unlocked，
## 取自quests 掃 unlock_npc_id＋DONE）。鎖定集＝預設鎖 減 已解鎖。
## 函式名禁含 clear：obj.clear() 在呼叫端會被解析成 Object 內建反射 clear、
## 靜默不打到自訂函式（實測踩坑）。名單內聯不引用 class 常數
## （跨腳本 call 鏈取值實測不穩），修改時與 DEFAULT_LOCKED 手工同步。
func apply_unlocked(unlocked_ids: Array) -> void:
	var defaults: Array = ["scholar_ianto"]
	var norm: Array = []
	for id in unlocked_ids:
		norm.append(String(id))
	for id in defaults:
		if norm.has(String(id)):
			_locked.erase(String(id))
		else:
			_locked[String(id)] = true


## 存檔快照：任務解鎖過的 id（DEFAULT_LOCKED 中目前已解鎖者）。
## 空名單＝沒解鎖過任何東西（合法值，語意見 apply_unlocked）
func unlocked_ids() -> Array:
	var out: Array = []
	for id in DEFAULT_LOCKED:
		if not _locked.has(String(id)):
			out.append(String(id))
	return out
