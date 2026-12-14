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


static func _faction_group(faction: StringName) -> String:
	return "hurtbox_player" if faction == FACTION_PLAYER else "hurtbox_monster"
