extends Node3D
## NPC（iter-36）：站樁角色＋互動氣泡。
## 由 WorldDirector 依 resources/npcs/*.tres（NpcDef）在進區時生成，
## 掛區域容器 "World" 下——切區連容器 free，零跨區殘留。
##
## 互動契約：玩家（group "player"）進入 trigger → 頭頂顯示「按 E 交談」；
## 按 interact（E / 觸控交談鍵）→ DialogueSystem.open_dialogue(def, self)。
## 模型用 Knight/Mage glb＋內建 AnimationPlayer 的 idle 循環（實素材鐵律：
## 不放純幾何人物）。
##
## ★ setup() 必須在 add_child（進樹）之前呼叫：--script 測試模式下根節點
## 不觸發 _ready，初始化全放 setup 才在兩種模式下行為一致（iter-16 舊坑）。

## 模型鍵 → glb 路徑（NpcDef.model 的取值域；.tres 直接寫絕對路徑會讓
## 內容定義綁死資源檔，用鍵查表維持分層）
const MODEL_PATHS := {
	&"KNIGHT": "res://assets/models/characters/Knight.glb",
	&"MAGE": "res://assets/models/characters/Mage.glb",
}

var def: Resource = null
var in_range := false
var _prompt: Label3D = null
var _anim: AnimationPlayer = null

@onready var model_root: Node3D = $ModelRoot
@onready var trigger: Area3D = $Trigger


func setup(npc_def: Resource, at: Vector3, face_yaw: float) -> void:
	def = npc_def
	position = at
	rotation.y = face_yaw


func _ready() -> void:
	add_to_group("npc")
	if def == null:
		return
	# 模型＋idle 循環（鍵查表，找不到退回 Knight）
	var path: String = MODEL_PATHS.get(def.model, MODEL_PATHS[&"KNIGHT"])
	var ps: PackedScene = load(path)
	if ps != null:
		var inst := ps.instantiate()
		model_root.add_child(inst)
		_anim = inst.find_child("AnimationPlayer", true, false) as AnimationPlayer
		if _anim != null:
			var idle := &""
			for a in _anim.get_animation_list():
				if String(a).to_lower().contains("idle"):
					idle = a
					break
			if idle != &"":
				_anim.play(idle, -0.1, Animation.LOOP_LINEAR)
			elif _anim.animation_count > 0:
				_anim.play(_anim.get_animation_name(0))
	# 互動氣泡（預設隱藏，進範圍才顯示）
	_prompt = Label3D.new()
	_prompt.text = "按 E 交談"
	_prompt.font = load("res://assets/fonts/NotoSansTC.ttf")
	_prompt.font_size = 40
	_prompt.outline_size = 12
	_prompt.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_prompt.no_depth_test = true
	_prompt.position = Vector3(0, 2.6, 0)
	_prompt.visible = false
	add_child(_prompt)
	# 觸發區（只認玩家層 2，同傳送門慣例）
	var col := trigger.get_node_or_null("Collision") as CollisionShape3D
	if col == null:
		col = CollisionShape3D.new()
		col.name = "Collision"
		trigger.add_child(col)
	var shape := SphereShape3D.new()
	shape.radius = 2.4
	col.shape = shape
	trigger.collision_mask = 2
	trigger.body_entered.connect(_on_body_entered)
	trigger.body_exited.connect(_on_body_exited)


func _on_body_entered(body: Node3D) -> void:
	if body != null and body.is_in_group("player"):
		in_range = true
		if _prompt != null:
			_prompt.visible = true


func _on_body_exited(body: Node3D) -> void:
	if body != null and body.is_in_group("player"):
		in_range = false
		if _prompt != null:
			_prompt.visible = false


## 對玩家面向（交談瞬間轉身，純yaw，不影響站位）
func face_player(p: Node3D) -> void:
	if p == null:
		return
	var d := p.global_position - global_position
	if d.length_squared() > 0.01:
		rotation.y = atan2(-d.x, -d.z)
