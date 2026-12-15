class_name Projectile
extends Area3D
## 投射物（火球）：直線飛行、命中 hurtbox 或生命期結束即結算

var speed := 14.0
var damage := 20.0
var lifetime := 3.0
var shooter: Node3D = null
var hit_vfx: PackedScene = null
var target_faction: StringName = CombatSystem.FACTION_MONSTER
var _dir := Vector3.FORWARD
var _age := 0.0
var _done := false
var _whoosh_played := false
var _target_is_boss := false

const EMBER_TEX := "res://assets/textures/fx/ember.png"


func _ready() -> void:
	# 群組＝給測試/系統清場用（探針開跑前收走滯留投射物，iter-27）
	add_to_group("projectile")
	collision_mask = 1 | (4 if target_faction == CombatSystem.FACTION_MONSTER else 2)
	area_entered.connect(_on_area)
	_build_visual()


func _build_visual() -> void:
	var mesh := SphereMesh.new()
	mesh.radius = 0.28
	mesh.height = 0.56
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.45, 0.1)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.5, 0.1)
	mat.emission_energy_multiplier = 3.0
	mesh.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	add_child(mi)
	var trail := GPUParticles3D.new()
	trail.amount = 24
	trail.lifetime = 0.4
	trail.local_coords = false
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3.ZERO
	pm.spread = 180.0
	pm.initial_velocity_min = 0.1
	pm.initial_velocity_max = 0.6
	pm.gravity = Vector3.ZERO
	pm.scale_min = 0.12
	pm.scale_max = 0.3
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1.0, 0.6, 0.15, 0.9))
	ramp.set_color(1, Color(0.7, 0.1, 0.0, 0.0))
	var gt := GradientTexture1D.new()
	gt.gradient = ramp
	pm.color_ramp = gt
	trail.process_material = pm
	var quad := QuadMesh.new()
	quad.size = Vector2(0.25, 0.25)
	var qm := StandardMaterial3D.new()
	qm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	qm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	qm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	qm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	qm.no_depth_test = true
	if ResourceLoader.exists(EMBER_TEX):
		qm.albedo_texture = load(EMBER_TEX)
	quad.material = qm
	trail.draw_pass_1 = quad
	add_child(trail)
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.5, 0.15)
	light.omni_range = 4.0
	light.omni_attenuation = 1.5
	add_child(light)


func _get_hurtbox(node: Node) -> Hurtbox:
	if node is Hurtbox:
		return node
	var hb := node.get_parent() as Hurtbox
	if hb != null:
		return hb
	# CharacterBody3D 直碰：取其 Hurtbox 子節點
	return node.get_node_or_null("Hurtbox") as Hurtbox


func launch(dir: Vector3, dmg: float, from: Node3D, vfx: PackedScene) -> void:
	_dir = dir.normalized()
	damage = dmg
	shooter = from
	hit_vfx = vfx
	if _dir.length_squared() > 0:
		rotation.y = atan2(-_dir.x, -_dir.z)
	_dir.y = 0.0


func _physics_process(delta: float) -> void:
	if _done:
		return
	_age += delta
	global_position += _dir * speed * delta
	# 飛行呼嘯（fireball_whoosh 檔一直閒置，這是它的場景）：只在發射者
	# 附近才聽得到（play_at 3D 衰減），不會掃過全場嗆聲
	if not _whoosh_played and _age >= 0.12:
		_whoosh_played = true
		Sfx.play_at(&"fireball_whoosh", global_position, -12.0, 1.0)
	if _age >= lifetime:
		_finish(false)


func _on_area(area: Area3D) -> void:
	_try_hit(_get_hurtbox(area))


func _try_hit(hb: Hurtbox) -> void:
	if _done or hb == null or hb.invincible:
		return
	if hb.owner_char == shooter:
		return
	var want := "hurtbox_monster" if target_faction == CombatSystem.FACTION_MONSTER else "hurtbox_player"
	if not hb.is_in_group(want):
		return
	_done = true
	_target_is_boss = bool((hb.owner_char as Node).get("is_boss")) if hb.owner_char != null else false
	hb.take_hit(damage, shooter)
	_finish(true)


func _finish(hit_something: bool) -> void:
	if hit_something:
		# 命中爆響：boss_hit 是低沉重擊檔，砍/炸 BOSS 疊一層分量
		if _target_is_boss:
			Sfx.play_at(&"boss_hit", global_position, -8.0, randf_range(0.95, 1.05))
		if hit_vfx != null:
			var fx := hit_vfx.instantiate()
			var sc := get_tree().current_scene
			if sc != null:
				sc.add_child(fx)
			fx.global_position = global_position
	queue_free()
