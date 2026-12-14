class_name MonsterAI
extends CharacterBase
## 魔物控制器：目標尋找、近戰延遲判定、遠程投射物。行為邏輯在 states/MonsterStates.gd

@export var melee_delay := 0.45
@export var melee_reach := 1.5
@export var cast_range := 14.0
@export var projectile_damage := 12.0
@export var projectile_scene: PackedScene
@export var cast_mana_cost := 10.0

var target: Node3D = null
var _sweep_due := 0.0
var _sweep_damage := 0.0
var _cast_pending := false


func _enter_hook() -> void:
	# faction 由 .tscn 設為 monster，不在運行期改（Godot 4.8 群組扭曲 bug）
	pass


func find_target() -> Node3D:
	var best: Node3D = null
	var best_d := sight_range_sq()
	for c in get_tree().get_nodes_in_group("hurtbox_player"):
		var hb := c as Hurtbox
		if hb == null or not is_instance_valid(hb) or hb.owner_char == null:
			continue
		if hb.owner_char.hp <= 0.0:
			continue
		var d := global_position.distance_squared_to(hb.owner_char.global_position)
		if d < best_d:
			best_d = d
			best = hb.owner_char
	return best


func sight_range_sq() -> float:
	var st := get_node_or_null("StateMachine/Main")
	var rng: float = st.get("sight_range") if st != null and st.get("sight_range") != null else 12.0
	return rng * rng


func melee_damage() -> float:
	return 8.0 * (stats.attack_damage_mult if stats else 1.0)


func schedule_melee_sweep(delay: float, damage: float) -> void:
	_sweep_due = delay
	_sweep_damage = damage


func cast_cost() -> float:
	return cast_mana_cost


func cast_projectile(target_node: Node3D) -> void:
	if projectile_scene == null or not spend_mana(cast_mana_cost):
		return
	play_state(&"Cast")
	_cast_pending = true
	_spawn_proj_at = 0.4
	_proj_target = target_node


var _spawn_proj_at := 0.0
var _proj_target: Node3D = null


func _physics_process(delta: float) -> void:
	super(delta)
	if _sweep_due > 0.0:
		_sweep_due -= delta
		if _sweep_due <= 0.0 and hp > 0.0 and target != null and is_instance_valid(target):
			CombatSystem.melee_sweep(get_tree(), self, -global_transform.basis.z,
				melee_reach, cos(deg_to_rad(60.0)), CombatSystem.FACTION_PLAYER, _sweep_damage)
	if _cast_pending:
		_spawn_proj_at -= delta
		if _spawn_proj_at <= 0.0:
			_cast_pending = false
			_do_spawn_projectile()


func _do_spawn_projectile() -> void:
	if hp <= 0.0 or _proj_target == null or not is_instance_valid(_proj_target) or projectile_scene == null:
		return
	var proj := projectile_scene.instantiate() as Projectile
	if proj == null:
		return
	var sc := get_tree().current_scene
	if sc != null:
		sc.add_child(proj)
	proj.global_position = global_position + Vector3(0, 1.4, 0)
	var dir := _proj_target.global_position - proj.global_position
	dir.y = 0
	proj.launch(dir.normalized(), projectile_damage, self, null)
	proj.target_faction = CombatSystem.FACTION_PLAYER
