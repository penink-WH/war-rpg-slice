class_name MonsterAI
extends CharacterBase
## 魔物控制器：目標尋找、近戰延遲判定、遠程投射物。行為邏輯在 states/MonsterStates.gd

@export var melee_delay := 0.45
@export var melee_reach := 1.5
@export var cast_range := 14.0
@export var projectile_damage := 12.0
@export var projectile_scene: PackedScene
@export var cast_mana_cost := 10.0
## 基礎近戰攻擊力（BOSS 場景覆寫提高）
@export var base_melee_damage := 8.0
## 直接指定動畫片段覆蓋 anim_map（BOSS 用旋擊取代普通揮砍）
var _anim_override := {}

var target: Node3D = null
var _sweeps: Array = []
var _cast_pending := false

## iter-41 減速狀態（冰霜新星）：剩餘秒數＋速度倍率（0.55＝減速 45%）。
## 數值來自 .tres（FrostNova.tres slow_pct/slow_duration），代碼只存狀態。
var _slow_left := 0.0
var _slow_mult := 1.0


## 給 AI 狀態類讀的移速倍率（無減速恆 1.0）。
func speed_scale() -> float:
	return _slow_mult if _slow_left > 0.0 else 1.0


func _enter_hook() -> void:
	# faction 由 .tscn 設為 monster，不在運行期改（Godot 4.8 群組扭曲 bug）
	pass


func _ready() -> void:
	super()
	# iter-41：接自己的受擊盒狀態訊號（nova 減速）。hurtbox 由 CharacterBase
	# _ready 認領，此處必已存在。只加不減：實例隨死亡一併 free。
	if hurtbox != null:
		hurtbox.status_applied.connect(_on_status_applied)


func _on_status_applied(kind: StringName, value: float, duration: float, _src: Node) -> void:
	if kind == &"slow":
		# 疊加刷新取最強：已有減速時留較狠的倍率、時長取較長的剩餘
		_slow_mult = minf(_slow_mult if _slow_left > 0.0 else 1.0, value)
		_slow_left = maxf(_slow_left, duration)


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
	return base_melee_damage * (stats.attack_damage_mult if stats else 1.0)


## 播一個 anim_map 之外的片段（BOSS 旋擊）
func play_state_named(clip: StringName) -> void:
	if anim == null or not anim.has_animation(clip):
		return
	anim_override[&"Attack"] = clip
	anim.play(clip, -0.1, Animation.LOOP_NONE)


## 排一個延遲近戰判定。支援多發（BOSS 旋擊掃兩圈）。
## reach/angle_rad 可放最後兩個參數（BOSS 大範圍 360 度）
func schedule_melee_sweep(delay: float, damage: float, reach := 0.0, angle_rad := 0.0) -> void:
	_sweeps.append({
		"due": delay,
		"damage": damage,
		"reach": reach if reach > 0.0 else melee_reach,
		"cos_half": cos((angle_rad if angle_rad > 0.0 else deg_to_rad(120.0)) * 0.5),
	})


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
	# iter-41 減速倒數（冰霜新星）：到時恢复全速。放在最前、Die 閘門之前——
	# 冰冻的怪躺著也要解凍（不然死後重生的殤屍狀態殘留）。
	if _slow_left > 0.0:
		_slow_left -= delta
		if _slow_left <= 0.0:
			_slow_mult = 1.0
	# Die 狀態（結算/重生等待）不跑 AI：MonsterAI 每幀按決策重設 velocity，
	# 父級 state 歸零壓不住（實測死亡後仍滑步）。velocity 歸零由
	# CharacterBase._physics_process 的 Die 閘門統一處理。
	if machine != null and machine.current != null \
			and StringName(String(machine.current.name)) == &"Die":
		super(delta)
		return
	super(delta)
	if not _sweeps.is_empty():
		var i := _sweeps.size()
		while i > 0:
			i -= 1
			var s: Dictionary = _sweeps[i]
			s["due"] -= delta
			if s["due"] <= 0.0:
				_sweeps.remove_at(i)
				if hp > 0.0:
					CombatSystem.melee_sweep(get_tree(), self, -global_transform.basis.z,
						s["reach"], s["cos_half"], CombatSystem.FACTION_PLAYER, s["damage"])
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
	# 法師出手：低音量 fireball_cast 當「火球來了」的聽覺預警
	# （玩家侧 -2dB，怪物侧輕一档）
	Sfx.play_at(&"fireball_cast", global_position, -8.0,
			randf_range(0.9, 1.0))
