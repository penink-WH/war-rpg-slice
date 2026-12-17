class_name CombatSystem
## 命中解算中樞：melee 扇形查詢與投射物都經這裡結算，避免各處散落判定

const FACTION_PLAYER := &"player"
const FACTION_MONSTER := &"monster"


static func melee_sweep(tree: SceneTree, origin: Node3D, facing: Vector3, reach: float, arc_cos: float, target_faction: StringName, damage: float) -> Array[Node3D]:
	var hits: Array[Node3D] = []
	for hb in tree.get_nodes_in_group(_faction_group(target_faction)):
		if not hb is Hurtbox or not is_instance_valid(hb):
			continue
		var box := hb as Hurtbox
		if box.invincible:
			continue
		var to := box.global_position - origin.global_position
		to.y = 0.0
		var dist := to.length()
		if dist > reach or dist < 0.01:
			continue
		var dir := to.normalized()
		var flat := Vector3(facing.x, 0, facing.z).normalized()
		if flat.dot(dir) < arc_cos:
			continue
		hits.append(box)
	for box3 in hits:
		box3.take_hit(damage, origin)
	return hits


## 圓形 AOE 解算（iter-41 nova）：以 origin 為圓心、radius 為半徑的所有
## 敵方 hurtbox（無方向判定）。on_hit 非空時先於傷害呼叫（減速等附加效果）。
static func aoe_blast(tree: SceneTree, origin: Node3D, radius: float,
		target_faction: StringName, damage: float, on_hit: Callable = Callable()) -> Array[Node3D]:
	var hits: Array[Node3D] = []
	for hb in tree.get_nodes_in_group(_faction_group(target_faction)):
		if not hb is Hurtbox or not is_instance_valid(hb):
			continue
		var box := hb as Hurtbox
		if box.invincible:
			continue
		var to := box.global_position - origin.global_position
		to.y = 0.0
		if to.length() > radius:
			continue
		hits.append(box)
	for box3 in hits:
		if on_hit.is_valid():
			on_hit.call(box3)
		box3.take_hit(damage, origin)
	return hits


## 取半徑內最近的敵方 hurtbox（iter-41 chain 首鎖）。無敵盒不跳。
static func nearest_hurtbox(tree: SceneTree, origin: Vector3, radius: float,
		target_faction: StringName, excluded: Array = []) -> Hurtbox:
	var best: Hurtbox = null
	var best_d := radius
	for hb in tree.get_nodes_in_group(_faction_group(target_faction)):
		if not hb is Hurtbox or not is_instance_valid(hb):
			continue
		var box := hb as Hurtbox
		if box.invincible or excluded.has(box.owner_char):
			continue
		var to := box.global_position - origin
		to.y = 0.0
		var dist := to.length()
		if dist <= best_d:
			best_d = dist
			best = box
	return best


## 傷害總線（iter-41）：所有「玩家技能傷害」經此進 hurtbox——
## 乘 stats.attack_damage_mult（與 PlayerAttackState._sweep 同規則）。
## 乘數從攻擊者身上取（duck：--script 模式 class_name 認不出）。
## from_node 為 null（來源已釋放）時不乘、直接丟擲——技能傷害不靜默消失。
static func deal_skill_damage(tree: SceneTree, box: Hurtbox,
		amount: float, from_node: Node3D) -> void:
	var mult := 1.0
	if is_instance_valid(from_node):
		var st: Variant = from_node.get("stats")
		if st != null:
			mult = float(st.get("attack_damage_mult"))
	box.take_hit(amount * mult, from_node)


static func _faction_group(faction: StringName) -> String:
	return "hurtbox_player" if faction == FACTION_PLAYER else "hurtbox_monster"
